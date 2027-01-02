import Foundation
import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class AgentViewModelTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    @MainActor
    func testConsentBlocksAnyCloudRequestUntilExplicitlyGranted() async throws {
        let preferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: false,
            proxyBaseURL: "https://agent.example.test",
            proxyToken: "proxy-token"
        )
        let sender = ScriptedAgentTurnSender()
        let viewModel = makeViewModel(preferences: preferences, sender: sender)

        await viewModel.send("今天有什么安排？")

        try expectEqual(sender.requests.count, 0)
        try expectTrue(viewModel.messages.isEmpty)
        try expectTrue(viewModel.errorMessage?.contains("授权") == true)
    }

    @MainActor
    func testLocalToolRoundSendsOnlyMinimalShiftDataAndUsesResponseChain() async throws {
        let preferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            proxyBaseURL: "https://agent.example.test/base/",
            proxyToken: "proxy-token-do-not-leak"
        )
        let sender = ScriptedAgentTurnSender(responses: [
            .success(
                AgentTurnResponse(
                    responseId: "resp_tool",
                    toolCalls: [
                        AgentToolCall(
                            callId: "call_shift",
                            name: AgentToolName.queryDateShift.rawValue,
                            arguments: #"{"date":"2026-12-30"}"#
                        )
                    ]
                )
            ),
            .success(
                AgentTurnResponse(
                    responseId: "resp_final",
                    message: "12月30日是早班，07:00–15:00。"
                )
            )
        ])
        let viewModel = makeViewModel(preferences: preferences, sender: sender)

        await viewModel.send("12 月 30 日上什么班？")

        try expectEqual(sender.requests.count, 2)
        let first = sender.requests[0]
        try expectEqual(first.previousResponseId, nil)
        try expectEqual(first.currentDate, "2026-12-30")
        try expectEqual(first.message, "12 月 30 日上什么班？")
        try expectEqual(first.toolResults, nil)
        let firstBody = String(data: try JSONEncoder().encode(first), encoding: .utf8) ?? ""
        try expectFalse(firstBody.contains("产品周会"))
        try expectFalse(firstBody.contains("private-note"))
        try expectFalse(firstBody.contains("proxy-token-do-not-leak"))

        let second = sender.requests[1]
        try expectEqual(second.previousResponseId, "resp_tool")
        try expectEqual(second.message, nil)
        try expectEqual(second.toolResults?.count, 1)
        let toolResult = try XCTUnwrap(second.toolResults?.first)
        try expectEqual(toolResult.callId, "call_shift")
        let shiftResult = try JSONDecoder().decode(
            AgentDateShiftResult.self,
            from: Data(toolResult.output.utf8)
        )
        try expectEqual(shiftResult.shift?.name, "早班")
        try expectEqual(shiftResult.shift?.timeSummary, "07:00–15:00")
        try expectFalse(toolResult.output.contains("产品周会"))
        try expectFalse(toolResult.output.contains("private-note"))
        try expectFalse(toolResult.output.contains("测试来源"))
        try expectFalse(toolResult.output.contains("shiftID"))

        try expectEqual(viewModel.messages.count, 3)
        try expectEqual(viewModel.messages[0].role, .user)
        try expectEqual(viewModel.messages[1].role, .assistant)
        try expectEqual(viewModel.messages[1].toolActivity?.title, "查询排班")
        try expectEqual(viewModel.messages[1].toolActivity?.status, .completed)
        if case let .shift(card)? = viewModel.messages[1].toolActivity?.card {
            try expectEqual(card.shift?.name, "早班")
            try expectEqual(card.shift?.timeSummary, "07:00–15:00")
        } else {
            try expectTrue(false, "Expected a structured shift card")
        }
        try expectEqual(viewModel.messages[2].role, .assistant)
        try expectEqual(viewModel.messages[2].text, "12月30日是早班，07:00–15:00。")
        try expectEqual(viewModel.conversationResponseID, "resp_final")
    }

    @MainActor
    func testToolRoundsAreLimitedAndLeaveNoPendingConversation() async throws {
        let preferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            proxyBaseURL: "https://agent.example.test",
            proxyToken: "proxy-token"
        )
        let sender = ScriptedAgentTurnSender()
        sender.handler = { _, count in
            AgentTurnResponse(
                responseId: "resp_\(count)",
                toolCalls: [
                    AgentToolCall(
                        callId: "call_\(count)",
                        name: AgentToolName.queryDateShift.rawValue,
                        arguments: #"{"date":"2026-12-30"}"#
                    )
                ]
            )
        }
        let viewModel = makeViewModel(preferences: preferences, sender: sender)

        await viewModel.send("一直查询")

        try expectEqual(sender.requests.count, 6)
        try expectEqual(sender.requests.last?.toolResults?.count, 1)
        try expectTrue(viewModel.errorMessage?.contains("步骤过多") == true)
        try expectEqual(viewModel.conversationResponseID, nil)
        try expectTrue(viewModel.messages.last?.isError == true)
    }

    @MainActor
    func testNetworkFailureNeverMutatesCalendarSnapshot() async throws {
        let preferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            proxyBaseURL: "https://agent.example.test",
            proxyToken: "proxy-token"
        )
        let snapshot = makeSnapshot()
        let sender = ScriptedAgentTurnSender()
        sender.handler = { _, _ in
            throw AgentClientError.transport("网络不可用，请检查连接后重试")
        }
        let viewModel = makeViewModel(
            preferences: preferences,
            sender: sender,
            snapshot: snapshot
        )

        await viewModel.send("今天有什么安排？")

        try expectEqual(snapshot.generatedAt, makeSnapshot().generatedAt)
        try expectEqual(snapshot.events.count, 1)
        try expectEqual(snapshot.attendanceShifts.count, 1)
        try expectEqual(snapshot.events.first?.notes, "private-note")
        try expectTrue(viewModel.errorMessage?.contains("网络不可用") == true)
        try expectTrue(viewModel.messages.last?.isError == true)
        try expectEqual(viewModel.conversationResponseID, nil)
    }

    @MainActor
    func testProxyConfigurationRequiresHTTPSAndCanBeSaved() throws {
        let preferences = InMemoryAgentPreferencesStore()
        let sender = ScriptedAgentTurnSender()
        let viewModel = makeViewModel(preferences: preferences, sender: sender)

        let insecureError = viewModel.saveProxyConfiguration(
            baseURL: "http://agent.example.test",
            newToken: "secret-token"
        )
        try expectTrue(insecureError?.contains("HTTPS") == true)
        try expectFalse(viewModel.isProxyConfigured)
        try expectEqual(preferences.proxyToken, nil)

        let saveError = viewModel.saveProxyConfiguration(
            baseURL: "https://agent.example.test/base/",
            newToken: "secret-token"
        )
        try expectEqual(saveError, nil)
        try expectTrue(viewModel.isProxyConfigured)
        try expectEqual(preferences.proxyBaseURL, "https://agent.example.test/base")
        try expectEqual(preferences.proxyToken, "secret-token")
        let configuration = try AgentProxyConfiguration(
            baseURLString: viewModel.proxyBaseURL,
            proxyToken: preferences.proxyToken ?? ""
        )
        try expectEqual(
            configuration.turnEndpoint.absoluteString,
            "https://agent.example.test/base/v1/agent/turn"
        )
    }

    @MainActor
    func testProviderConfigurationStoresKeysPerProviderAndValidatesCompatibleURL() throws {
        let preferences = InMemoryAgentPreferencesStore(connectionMode: .direct)
        let sender = ScriptedAgentTurnSender()
        let viewModel = makeViewModel(preferences: preferences, sender: sender)

        let invalidURL = viewModel.saveConfiguration(
            baseURL: "https://agent.example.test",
            newProxyToken: "proxy-token",
            provider: .openAICompatible,
            model: "custom-vision",
            providerBaseURL: "http://llm.example.test/v1",
            newProviderAPIKey: "custom-key",
            connectionMode: .direct
        )
        try expectTrue(invalidURL?.contains("HTTPS") == true)
        try expectEqual(preferences.proxyToken, nil)

        let anthropicError = viewModel.saveConfiguration(
            baseURL: "https://agent.example.test",
            newProxyToken: "proxy-token",
            provider: .anthropic,
            model: "claude-vision-test",
            providerBaseURL: "",
            newProviderAPIKey: "anthropic-secret",
            connectionMode: .direct
        )
        try expectTrue(anthropicError?.contains("不支持 API Key 直连") == true)

        let qwenError = viewModel.saveConfiguration(
            baseURL: "https://agent.example.test",
            newProxyToken: "",
            provider: .qwen,
            model: "qwen-vl-test",
            providerBaseURL: "",
            newProviderAPIKey: "qwen-secret",
            connectionMode: .direct
        )
        try expectEqual(qwenError, nil)
        try expectEqual(viewModel.provider, .qwen)
        try expectEqual(preferences.providerKeys[.qwen], "qwen-secret")
        try expectTrue(viewModel.hasProviderAPIKey(for: .qwen))

        let proxyError = viewModel.saveConfiguration(
            baseURL: "https://agent.example.test",
            newProxyToken: "proxy-token",
            provider: .anthropic,
            model: "claude-vision-test",
            providerBaseURL: "",
            newProviderAPIKey: "must-not-be-uploaded",
            connectionMode: .proxy
        )
        try expectEqual(proxyError, nil)
        try expectEqual(preferences.providerKeys[.qwen], "qwen-secret")
        try expectEqual(preferences.providerKeys[.anthropic], nil)

        viewModel.removeProxyConfiguration()
        try expectEqual(preferences.providerKeys[.qwen], "qwen-secret")
        try expectEqual(preferences.proxyToken, nil)
    }

    @MainActor
    func testImageOnlyMessageUsesSelectedProviderWithoutEmbeddingAPIKeyInBody() async throws {
        let preferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            connectionMode: .direct
        )
        let sender = ScriptedAgentTurnSender(responses: [
            .success(AgentTurnResponse(responseId: "resp_image", message: "图片已分析。"))
        ])
        let viewModel = makeViewModel(preferences: preferences, sender: sender)
        let saveError = viewModel.saveConfiguration(
            baseURL: "https://agent.example.test",
            newProxyToken: "proxy-token",
            provider: .openAICompatible,
            model: "vision-compatible-test",
            providerBaseURL: "https://llm.example.test/v1",
            newProviderAPIKey: "provider-secret-do-not-leak",
            connectionMode: .direct
        )
        try expectEqual(saveError, nil)

        let imageData = Data([0xff, 0xd8, 0xff, 0xd9])
        let payload = AgentImagePayload(mediaType: "image/jpeg", data: imageData)
        await viewModel.send("", images: [payload])

        try expectEqual(sender.requests.count, 1)
        let request = sender.requests[0]
        try expectEqual(request.provider, .openAICompatible)
        try expectEqual(request.model, "vision-compatible-test")
        try expectEqual(request.baseURL, "https://llm.example.test/v1")
        try expectEqual(request.message, "")
        try expectEqual(request.images, [payload])
        let encoded = String(data: try JSONEncoder().encode(request), encoding: .utf8) ?? ""
        try expectFalse(encoded.contains("provider-secret-do-not-leak"))
        try expectEqual(viewModel.messages.first?.images.first?.data, imageData)
        try expectEqual(viewModel.messages.last?.text, "图片已分析。")
    }

    @MainActor
    func testDeepSeekProviderUsesOfficialDefaultsAndRejectsImagesLocally() async throws {
        let preferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            connectionMode: .direct
        )
        let sender = ScriptedAgentTurnSender(responses: [
            .success(AgentTurnResponse(responseId: "conv_deepseek", message: "今天没有日程。"))
        ])
        let viewModel = makeViewModel(preferences: preferences, sender: sender)

        let saveError = viewModel.saveConfiguration(
            baseURL: "https://agent.example.test",
            newProxyToken: "proxy-token",
            provider: .deepSeek,
            model: AgentProviderKind.deepSeek.defaultModel,
            providerBaseURL: "",
            newProviderAPIKey: "deepseek-provider-secret",
            connectionMode: .direct
        )
        try expectEqual(saveError, nil)
        try expectEqual(viewModel.provider, .deepSeek)
        try expectEqual(viewModel.model, "deepseek-chat")
        try expectEqual(viewModel.providerBaseURL, "https://api.deepseek.com/v1")
        try expectFalse(viewModel.provider.supportsImages)
        try expectEqual(preferences.providerKeys[.deepSeek], "deepseek-provider-secret")

        let imagePayload = AgentImagePayload(
            mediaType: "image/jpeg",
            data: Data([0xff, 0xd8, 0xff, 0xd9])
        )
        await viewModel.send("看这张图片", images: [imagePayload])
        try expectEqual(sender.requests.count, 0)
        try expectTrue(viewModel.errorMessage?.contains("不支持图片") == true)
        try expectTrue(viewModel.messages.isEmpty)

        await viewModel.send("今天有什么安排？")
        try expectEqual(sender.requests.count, 1)
        let request = sender.requests[0]
        try expectEqual(request.provider, .deepSeek)
        try expectEqual(request.model, "deepseek-chat")
        try expectEqual(request.baseURL, "https://api.deepseek.com/v1")
        try expectEqual(request.images, nil)
        let encoded = String(data: try JSONEncoder().encode(request), encoding: .utf8) ?? ""
        try expectFalse(encoded.contains("deepseek-provider-secret"))
    }

    func testUserDefaultsAgentPreferencesDefaultToDirectMode() throws {
        let suiteName = "DingLiTests.AgentPrefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsAgentPreferencesStore(
            defaults: defaults,
            tokenLoader: { nil },
            tokenSaver: { _ in },
            tokenDeleter: {},
            providerKeyLoader: { _ in nil },
            providerKeySaver: { _, _ in },
            providerKeyDeleter: { _ in }
        )

        try expectEqual(store.connectionMode, .direct)
        try expectEqual(store.proxyBaseURL, "")
        try expectEqual(store.loadProxyToken(), nil)
    }

    @MainActor
    func testDirectModeNeedsNoProxyAndProxyModeNeverUploadsPersonalKey() async throws {
        var captured: [AgentExecutionConfiguration] = []
        let directSender = ScriptedAgentTurnSender(responses: [
            .success(AgentTurnResponse(responseId: "direct_1", message: "直连成功。"))
        ])
        let directPreferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            connectionMode: .direct,
            providerKeys: [.openAI: "direct-personal-key"]
        )
        let directViewModel = makeViewModel(
            preferences: directPreferences,
            sender: directSender,
            onConfiguration: { captured.append($0) }
        )
        try expectTrue(directViewModel.isConfigured)
        await directViewModel.send("今天有什么安排？")
        try expectEqual(directSender.requests.count, 1)
        guard case let .direct(configuration) = captured.first else {
            try expectTrue(false, "Expected direct configuration")
            return
        }
        try expectEqual(configuration.provider, .openAI)
        try expectEqual(configuration.apiKey, "direct-personal-key")
        try expectEqual(configuration.baseURL.absoluteString, "https://api.openai.com/v1")
        try expectEqual(directPreferences.proxyToken, nil)

        let proxySender = ScriptedAgentTurnSender(responses: [
            .success(AgentTurnResponse(responseId: "resp_proxy", message: "代理成功。"))
        ])
        let proxyPreferences = InMemoryAgentPreferencesStore(
            isCloudConsentGranted: true,
            connectionMode: .proxy,
            proxyBaseURL: "https://agent.example.test",
            proxyToken: "proxy-token",
            providerKeys: [.openAI: "must-stay-local"]
        )
        let proxyViewModel = makeViewModel(
            preferences: proxyPreferences,
            sender: proxySender,
            onConfiguration: { captured.append($0) }
        )
        await proxyViewModel.send("今天有什么安排？")
        try expectEqual(proxySender.requests.count, 1)
        guard case let .proxy(proxyConfiguration) = captured.last else {
            try expectTrue(false, "Expected proxy configuration")
            return
        }
        try expectEqual(proxyConfiguration.providerAPIKey, nil)
        try expectEqual(proxyConfiguration.turnEndpoint.absoluteString, "https://agent.example.test/v1/agent/turn")
    }

    func testDirectConfigurationRequiresHTTPSKeyAndSupportedProvider() throws {
        do {
            _ = try AgentDirectConfiguration(
                provider: .openAICompatible,
                model: "vision-model",
                baseURLString: "http://llm.example.test/v1",
                apiKey: "secret"
            )
            try expectTrue(false, "HTTP should be rejected")
            return
        } catch let error as AgentConfigurationError {
            try expectEqual(error, .invalidProviderURL)
        }
        do {
            _ = try AgentDirectConfiguration(
                provider: .anthropic,
                model: "claude-test",
                baseURLString: "https://api.anthropic.com/v1",
                apiKey: "secret"
            )
            try expectTrue(false, "Anthropic direct mode should be rejected")
            return
        } catch let error as AgentConfigurationError {
            try expectEqual(error, .providerNotSupportedDirectly)
        }
        do {
            _ = try AgentDirectConfiguration(
                provider: .openAI,
                model: "gpt-test",
                baseURLString: "",
                apiKey: ""
            )
            try expectTrue(false, "Empty API key should be rejected")
            return
        } catch let error as AgentConfigurationError {
            try expectEqual(error, .missingProviderAPIKey)
        }

        let fullEndpoint = try AgentDirectConfiguration(
            provider: .openAICompatible,
            model: "custom-model",
            baseURLString: "https://llm.example.test/v1/chat/completions",
            apiKey: "secret"
        )
        try expectEqual(
            fullEndpoint.chatCompletionsEndpoint.absoluteString,
            "https://llm.example.test/v1/chat/completions"
        )
        let deepSeek = try AgentDirectConfiguration(
            provider: .deepSeek,
            model: "deepseek-chat",
            baseURLString: "",
            apiKey: "secret"
        )
        try expectEqual(
            deepSeek.chatCompletionsEndpoint.absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
    }

    func testDirectClientSupportsImageToolCallingAndConversationContinuation() async throws {
        let configuration = try AgentDirectConfiguration(
            provider: .openAICompatible,
            model: "vision-direct-test",
            baseURLString: "https://llm.example.test/v1",
            apiKey: "direct-provider-secret"
        )
        let session = makeMockSession()
        var capturedRequests: [URLRequest] = []
        var responseIndex = 0
        MockAgentURLProtocol.handler = { request in
            capturedRequests.append(request)
            responseIndex += 1
            let body: String
            if responseIndex == 1 {
                body = """
                {"choices":[{"message":{"role":"assistant","content":null,"tool_calls":[{"id":"call_direct_1","type":"function","function":{"name":"query_date_shift","arguments":"{\\"date\\":\\"2026-12-30\\"}"}}]}}]}
                """
            } else {
                body = """
                {"choices":[{"message":{"role":"assistant","content":"12 月 30 日是早班 07:00–15:00。"}}]}
                """
            }
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }
        defer { MockAgentURLProtocol.handler = nil }

        let image = AgentImagePayload(
            mediaType: "image/jpeg",
            data: Data([0xff, 0xd8, 0xff, 0xd9])
        )
        let client = AgentDirectClient(configuration: configuration, session: session)
        let first = try await client.sendTurn(
            AgentTurnRequest(
                previousResponseId: nil,
                currentDate: "2026-12-30",
                provider: .openAICompatible,
                model: "vision-direct-test",
                baseURL: "https://llm.example.test/v1",
                message: "结合图片看排班",
                images: [image],
                toolResults: nil
            )
        )
        try expectTrue(first.responseId.hasPrefix("direct_"))
        try expectEqual(first.toolCalls.first?.callId, "call_direct_1")
        try expectEqual(first.toolCalls.first?.name, "query_date_shift")

        let firstRequest = try XCTUnwrap(capturedRequests.first)
        try expectEqual(
            firstRequest.url?.absoluteString,
            "https://llm.example.test/v1/chat/completions"
        )
        try expectEqual(
            firstRequest.value(forHTTPHeaderField: "Authorization"),
            "Bearer direct-provider-secret"
        )
        let firstBodyData = try XCTUnwrap(requestBody(from: firstRequest))
        let firstBody = try XCTUnwrap(
            JSONSerialization.jsonObject(with: firstBodyData) as? [String: Any]
        )
        try expectEqual(firstBody["model"] as? String, "vision-direct-test")
        let messages = try XCTUnwrap(firstBody["messages"] as? [[String: Any]])
        try expectEqual(messages.first?["role"] as? String, "system")
        let userContent = try XCTUnwrap(messages.dropFirst().first?["content"] as? [[String: Any]])
        try expectTrue(userContent.contains { $0["type"] as? String == "image_url" })
        let tools = try XCTUnwrap(firstBody["tools"] as? [[String: Any]])
        try expectEqual(tools.count, AgentToolName.allCases.count)
        try expectFalse(
            String(data: firstBodyData, encoding: .utf8)?
                .contains("direct-provider-secret") == true
        )

        let second = try await client.sendTurn(
            AgentTurnRequest(
                previousResponseId: first.responseId,
                currentDate: "2026-12-30",
                provider: .openAICompatible,
                model: "vision-direct-test",
                baseURL: "https://llm.example.test/v1",
                message: nil,
                toolResults: [
                    AgentToolResultPayload(
                        callId: "call_direct_1",
                        output: #"{"date":"2026-12-30","found":true}"#
                    )
                ]
            )
        )
        try expectEqual(second.responseId, first.responseId)
        try expectEqual(second.message, "12 月 30 日是早班 07:00–15:00。")
        let secondRequest = try XCTUnwrap(capturedRequests.last)
        let secondBodyData = try XCTUnwrap(requestBody(from: secondRequest))
        let secondBody = try XCTUnwrap(
            JSONSerialization.jsonObject(with: secondBodyData) as? [String: Any]
        )
        let secondMessages = try XCTUnwrap(secondBody["messages"] as? [[String: Any]])
        try expectEqual(secondMessages.last?["role"] as? String, "tool")
        try expectEqual(secondMessages.last?["tool_call_id"] as? String, "call_direct_1")
    }

    func testProxyClientSendsBearerTokenAndDecodesToolCall() async throws {
        let configuration = try AgentProxyConfiguration(
            baseURLString: "https://agent.example.test/base",
            proxyToken: "proxy-token",
            providerAPIKey: "provider-secret"
        )
        let session = makeMockSession()
        var capturedRequest: URLRequest?
        MockAgentURLProtocol.handler = { request in
            capturedRequest = request
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = Data(
                #"{"responseId":"resp_1","message":null,"toolCalls":[{"callId":"call_1","name":"query_date_events","arguments":"{\"date\":\"2026-12-30\"}"}]}"#.utf8
            )
            return (response, body)
        }
        defer { MockAgentURLProtocol.handler = nil }
        let client = AgentProxyClient(configuration: configuration, session: session)
        let request = AgentTurnRequest(
            previousResponseId: nil,
            currentDate: "2026-12-30",
            message: "今天有什么安排？",
            toolResults: nil
        )

        let response = try await client.sendTurn(request)

        try expectEqual(response.responseId, "resp_1")
        try expectEqual(response.toolCalls.count, 1)
        try expectEqual(response.toolCalls.first?.name, "query_date_events")
        let sent = try XCTUnwrap(capturedRequest)
        try expectEqual(
            sent.url?.absoluteString,
            "https://agent.example.test/base/v1/agent/turn"
        )
        try expectEqual(sent.httpMethod, "POST")
        try expectEqual(
            sent.value(forHTTPHeaderField: "Authorization"),
            "Bearer proxy-token"
        )
        try expectEqual(
            sent.value(forHTTPHeaderField: "X-Agent-API-Key"),
            "provider-secret"
        )
        let body = try XCTUnwrap(requestBody(from: sent))
        let decoded = try JSONDecoder().decode(AgentTurnRequest.self, from: body)
        try expectEqual(decoded, request)
        try expectFalse(String(data: body, encoding: .utf8)?.contains("proxy-token") == true)
        try expectFalse(String(data: body, encoding: .utf8)?.contains("provider-secret") == true)
    }

    func testProxyClientMapsUnauthorizedResponseWithoutLeakingResponseBody() async throws {
        let configuration = try AgentProxyConfiguration(
            baseURLString: "https://agent.example.test",
            proxyToken: "wrong-token"
        )
        let session = makeMockSession()
        MockAgentURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"error":"sensitive upstream detail"}"#.utf8))
        }
        defer { MockAgentURLProtocol.handler = nil }
        let client = AgentProxyClient(configuration: configuration, session: session)
        var caught: AgentClientError?

        do {
            _ = try await client.sendTurn(
                AgentTurnRequest(
                    previousResponseId: nil,
                    currentDate: "2026-12-30",
                    message: "你好",
                    toolResults: nil
                )
            )
        } catch {
            caught = error as? AgentClientError
        }

        try expectEqual(caught, .unauthorized)
        try expectFalse(caught?.localizedDescription.contains("sensitive") == true)
    }

    func testProxyClientMapsExpiredConversationState() async throws {
        let configuration = try AgentProxyConfiguration(
            baseURLString: "https://agent.example.test",
            proxyToken: "proxy-token"
        )
        let session = makeMockSession()
        MockAgentURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 409,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"error":"对话上下文已失效"}"#.utf8))
        }
        defer { MockAgentURLProtocol.handler = nil }
        let client = AgentProxyClient(configuration: configuration, session: session)
        var caught: AgentClientError?

        do {
            _ = try await client.sendTurn(
                AgentTurnRequest(
                    previousResponseId: "conv_expired",
                    currentDate: "2026-12-30",
                    message: "继续",
                    toolResults: nil
                )
            )
        } catch {
            caught = error as? AgentClientError
        }

        try expectEqual(caught, .conversationExpired)
    }

    @MainActor
    private func makeViewModel(
        preferences: InMemoryAgentPreferencesStore,
        sender: ScriptedAgentTurnSender,
        snapshot: CalendarSnapshot? = nil,
        onConfiguration: ((AgentExecutionConfiguration) -> Void)? = nil
    ) -> AgentViewModel {
        let calendar = Calendar.dingLi(firstWeekday: 2, timeZone: shanghai)
        let value = snapshot ?? makeSnapshot()
        return AgentViewModel(
            preferences: preferences,
            clientFactory: { configuration in
                onConfiguration?(configuration)
                return sender
            },
            snapshotProvider: { value },
            calendarProvider: { calendar },
            todayProvider: { self.date(2026, 12, 30, 8, 0) }
        )
    }

    private func makeMockSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockAgentURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func requestBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return nil
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else {
                break
            }
            data.append(buffer, count: count)
        }
        return data
    }

    private func makeSnapshot() -> CalendarSnapshot {
        let shift = AttendanceShift(
            id: "s1",
            date: date(2026, 12, 30, 0, 0),
            name: "早班",
            shiftID: "early-id-private",
            segments: [
                AttendanceShiftSegment(
                    id: "segment",
                    start: ShiftTime(hour: 7, minute: 0),
                    end: ShiftTime(hour: 15, minute: 0)
                )
            ],
            rests: [],
            workMinutes: 480,
            isRestDay: false,
            sourceLabel: "测试来源",
            syncedAt: date(2026, 12, 29, 20, 0)
        )
        let event = CalendarEvent(
            id: "event-private-id",
            uid: "event-private-uid",
            title: "产品周会",
            start: date(2026, 12, 30, 9, 0),
            end: date(2026, 12, 30, 10, 0),
            isAllDay: false,
            location: "6F",
            notes: "private-note",
            meetingURL: URL(string: "https://meeting.example.test/private"),
            attendees: [
                CalendarAttendee(
                    id: "attendee-private-id",
                    name: "林晓",
                    email: "lin@example.com",
                    status: "accepted"
                )
            ],
            organizer: "林晓",
            source: .demo,
            calendarName: "私密日历名",
            colorHex: "#247A64",
            status: .confirmed,
            isRecurring: false
        )
        return CalendarSnapshot(
            generatedAt: date(2026, 12, 29, 20, 0),
            events: [event],
            attendanceShifts: [shift],
            source: .demo,
            sourceLabel: "测试",
            connectedCalendarCount: 1,
            lastError: nil
        )
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int,
        _ minute: Int
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghai
        return calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute
            )
        ) ?? Date()
    }
}

private final class InMemoryAgentPreferencesStore: AgentPreferencesStoring {
    var isCloudConsentGranted: Bool
    var connectionMode: AgentConnectionMode
    var proxyBaseURL: String
    var proxyToken: String?
    var provider: AgentProviderKind
    var model: String
    var providerBaseURL: String
    var providerKeys: [AgentProviderKind: String]
    var saveError: Error?

    init(
        isCloudConsentGranted: Bool = false,
        connectionMode: AgentConnectionMode = .proxy,
        proxyBaseURL: String = "",
        proxyToken: String? = nil,
        provider: AgentProviderKind = .openAI,
        model: String = AgentProviderKind.openAI.defaultModel,
        providerBaseURL: String = "",
        providerKeys: [AgentProviderKind: String] = [:]
    ) {
        self.isCloudConsentGranted = isCloudConsentGranted
        self.connectionMode = connectionMode
        self.proxyBaseURL = proxyBaseURL
        self.proxyToken = proxyToken
        self.provider = provider
        self.model = model
        self.providerBaseURL = providerBaseURL
        self.providerKeys = providerKeys
    }

    func loadProxyToken() -> String? {
        proxyToken
    }

    func saveProxyToken(_ token: String) throws {
        if let saveError {
            throw saveError
        }
        proxyToken = token
    }

    func deleteProxyToken() {
        proxyToken = nil
    }

    func loadProviderAPIKey(for provider: AgentProviderKind) -> String? {
        providerKeys[provider]
    }

    func saveProviderAPIKey(
        _ key: String,
        for provider: AgentProviderKind
    ) throws {
        if let saveError {
            throw saveError
        }
        providerKeys[provider] = key
    }

    func deleteProviderAPIKey(for provider: AgentProviderKind) {
        providerKeys.removeValue(forKey: provider)
    }
}

private final class ScriptedAgentTurnSender: AgentTurnSending {
    var responses: [Result<AgentTurnResponse, Error>]
    var requests: [AgentTurnRequest] = []
    var handler: ((AgentTurnRequest, Int) throws -> AgentTurnResponse)?

    init(responses: [Result<AgentTurnResponse, Error>] = []) {
        self.responses = responses
    }

    func sendTurn(_ request: AgentTurnRequest) async throws -> AgentTurnResponse {
        requests.append(request)
        if let handler {
            return try handler(request, requests.count)
        }
        guard !responses.isEmpty else {
            throw AgentClientError.invalidResponse
        }
        return try responses.removeFirst().get()
    }
}

private final class MockAgentURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(
                self,
                didFailWithError: URLError(.cannotLoadFromNetwork)
            )
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
