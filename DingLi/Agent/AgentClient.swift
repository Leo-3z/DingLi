import Foundation

protocol AgentTurnSending {
    func sendTurn(_ request: AgentTurnRequest) async throws -> AgentTurnResponse
}

struct AgentProxyClient: AgentTurnSending {
    private let configuration: AgentProxyConfiguration
    private let session: URLSession

    init(
        configuration: AgentProxyConfiguration,
        session: URLSession? = nil
    ) {
        self.configuration = configuration
        if let session {
            self.session = session
        } else {
            let sessionConfiguration = URLSessionConfiguration.ephemeral
            sessionConfiguration.urlCache = nil
            sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
            sessionConfiguration.httpCookieStorage = nil
            sessionConfiguration.httpShouldSetCookies = false
            sessionConfiguration.timeoutIntervalForRequest = 60
            sessionConfiguration.timeoutIntervalForResource = 90
            sessionConfiguration.waitsForConnectivity = false
            self.session = URLSession(configuration: sessionConfiguration)
        }
    }

    func sendTurn(_ request: AgentTurnRequest) async throws -> AgentTurnResponse {
        var urlRequest = URLRequest(url: configuration.turnEndpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 60
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue(
            "Bearer \(configuration.proxyToken)",
            forHTTPHeaderField: "Authorization"
        )
        if let providerAPIKey = configuration.providerAPIKey,
           !providerAPIKey.isEmpty {
            urlRequest.setValue(providerAPIKey, forHTTPHeaderField: "X-Agent-API-Key")
        }

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw AgentClientError.invalidRequest(nil)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let error as URLError {
            throw AgentClientError.transport(Self.message(for: error))
        } catch {
            throw AgentClientError.transport("无法连接 Agent 代理，请检查网络后重试")
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AgentClientError.invalidResponse
        }
        guard data.count <= 1_000_000 else {
            throw AgentClientError.invalidResponse
        }

        if (200..<300).contains(httpResponse.statusCode) {
            do {
                return try JSONDecoder().decode(AgentTurnResponse.self, from: data)
            } catch {
                throw AgentClientError.invalidResponse
            }
        }

        let serverMessage = Self.serverMessage(from: data)
        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw AgentClientError.unauthorized
        }
        if httpResponse.statusCode == 409 {
            throw AgentClientError.conversationExpired
        }
        if httpResponse.statusCode == 400 || httpResponse.statusCode == 422 {
            throw AgentClientError.invalidRequest(serverMessage)
        }
        throw AgentClientError.requestFailed(
            status: httpResponse.statusCode,
            message: serverMessage
        )
    }

    private static func serverMessage(from data: Data) -> String? {
        guard let envelope = try? JSONDecoder().decode(AgentProxyErrorEnvelope.self, from: data),
              let message = envelope.error?.trimmingCharacters(in: .whitespacesAndNewlines),
              !message.isEmpty else {
            return nil
        }
        return String(message.prefix(240))
    }

    private static func message(for error: URLError) -> String {
        switch error.code {
        case .timedOut:
            return "Agent 请求超时，请稍后重试"
        case .notConnectedToInternet, .networkConnectionLost:
            return "网络不可用，请检查连接后重试"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "无法连接 Agent 代理，请检查代理地址"
        case .secureConnectionFailed, .serverCertificateUntrusted:
            return "无法建立安全连接，请检查代理证书"
        case .cancelled:
            return "Agent 请求已取消"
        default:
            return "无法连接 Agent 代理，请检查网络后重试"
        }
    }
}

private struct AgentProxyErrorEnvelope: Decodable {
    let error: String?
}
