import Foundation

protocol AgentPreferencesStoring: AnyObject {
    var isCloudConsentGranted: Bool { get set }
    var connectionMode: AgentConnectionMode { get set }
    var proxyBaseURL: String { get set }
    var provider: AgentProviderKind { get set }
    var model: String { get set }
    var providerBaseURL: String { get set }
    func loadProxyToken() -> String?
    func saveProxyToken(_ token: String) throws
    func deleteProxyToken()
    func loadProviderAPIKey(for provider: AgentProviderKind) -> String?
    func saveProviderAPIKey(_ key: String, for provider: AgentProviderKind) throws
    func deleteProviderAPIKey(for provider: AgentProviderKind)
}

final class UserDefaultsAgentPreferencesStore: AgentPreferencesStoring {
    private enum Key {
        static let cloudConsent = "dingli.agent.cloud-consent.v1"
        static let connectionMode = "dingli.agent.connection-mode.v1"
        static let proxyBaseURL = "dingli.agent.proxy-base-url.v1"
        static let provider = "dingli.agent.provider.v1"
        static let model = "dingli.agent.model.v1"
        static let providerBaseURL = "dingli.agent.provider-base-url.v1"
    }

    private let defaults: UserDefaults
    private let tokenLoader: () -> String?
    private let tokenSaver: (String) throws -> Void
    private let tokenDeleter: () -> Void
    private let providerKeyLoader: (AgentProviderKind) -> String?
    private let providerKeySaver: (String, AgentProviderKind) throws -> Void
    private let providerKeyDeleter: (AgentProviderKind) -> Void

    init(
        defaults: UserDefaults = .standard,
        tokenLoader: @escaping () -> String? = {
            KeychainStore.loadPassword(account: KeychainStore.agentProxyTokenAccount)
        },
        tokenSaver: @escaping (String) throws -> Void = { token in
            try KeychainStore.save(
                password: token,
                account: KeychainStore.agentProxyTokenAccount
            )
        },
        tokenDeleter: @escaping () -> Void = {
            KeychainStore.deletePassword(account: KeychainStore.agentProxyTokenAccount)
        },
        providerKeyLoader: @escaping (AgentProviderKind) -> String? = { provider in
            KeychainStore.loadPassword(
                account: KeychainStore.agentProviderAPIKeyAccount(for: provider.rawValue)
            )
        },
        providerKeySaver: @escaping (String, AgentProviderKind) throws -> Void = { key, provider in
            try KeychainStore.save(
                password: key,
                account: KeychainStore.agentProviderAPIKeyAccount(for: provider.rawValue)
            )
        },
        providerKeyDeleter: @escaping (AgentProviderKind) -> Void = { provider in
            KeychainStore.deletePassword(
                account: KeychainStore.agentProviderAPIKeyAccount(for: provider.rawValue)
            )
        }
    ) {
        self.defaults = defaults
        self.tokenLoader = tokenLoader
        self.tokenSaver = tokenSaver
        self.tokenDeleter = tokenDeleter
        self.providerKeyLoader = providerKeyLoader
        self.providerKeySaver = providerKeySaver
        self.providerKeyDeleter = providerKeyDeleter
    }

    var isCloudConsentGranted: Bool {
        get { defaults.bool(forKey: Key.cloudConsent) }
        set { defaults.set(newValue, forKey: Key.cloudConsent) }
    }

    var proxyBaseURL: String {
        get { defaults.string(forKey: Key.proxyBaseURL) ?? "" }
        set { defaults.set(newValue, forKey: Key.proxyBaseURL) }
    }

    var connectionMode: AgentConnectionMode {
        get {
            guard let rawValue = defaults.string(forKey: Key.connectionMode) else {
                return .direct
            }
            return AgentConnectionMode(rawValue: rawValue) ?? .direct
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.connectionMode)
        }
    }

    var provider: AgentProviderKind {
        get {
            guard let rawValue = defaults.string(forKey: Key.provider) else {
                return .openAI
            }
            return AgentProviderKind(rawValue: rawValue) ?? .openAI
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.provider)
        }
    }

    var model: String {
        get { defaults.string(forKey: Key.model) ?? "" }
        set { defaults.set(newValue, forKey: Key.model) }
    }

    var providerBaseURL: String {
        get { defaults.string(forKey: Key.providerBaseURL) ?? "" }
        set { defaults.set(newValue, forKey: Key.providerBaseURL) }
    }

    func loadProxyToken() -> String? {
        tokenLoader()
    }

    func saveProxyToken(_ token: String) throws {
        try tokenSaver(token)
    }

    func deleteProxyToken() {
        tokenDeleter()
    }

    func loadProviderAPIKey(for provider: AgentProviderKind) -> String? {
        providerKeyLoader(provider)
    }

    func saveProviderAPIKey(_ key: String, for provider: AgentProviderKind) throws {
        try providerKeySaver(key, provider)
    }

    func deleteProviderAPIKey(for provider: AgentProviderKind) {
        providerKeyDeleter(provider)
    }
}
