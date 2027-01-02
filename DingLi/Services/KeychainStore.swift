import Foundation
import Security

enum KeychainStore {
    private static let service = "com.leo.dingli.5v6jyycx4v.caldav"
    static let calDAVPasswordAccount = "dingtalk-caldav-password"
    static let attendanceAccessTokenAccount = "dingtalk-attendance-access-token"
    static let attendanceGatewayTokenAccount = "dingtalk-attendance-gateway-token"
    static let agentProxyTokenAccount = "agent-proxy-bearer-token"

    static func agentProviderAPIKeyAccount(for provider: String) -> String {
        "agent-provider-api-key-\(provider)"
    }

    static func save(password: String, account: String) throws {
        let data = Data(password.utf8)
        do {
            try saveUsingDataProtectionKeychain(data, account: account)
        } catch KeychainError.unhandled(let status) {
            #if targetEnvironment(macCatalyst) || os(macOS)
            // Mac Catalyst 的本地临时签名没有 team entitlement。此时退回登录钥匙串，
            // 仍由系统 Keychain 加密，而不是把密码写入文件或 UserDefaults。
            if status == errSecMissingEntitlement {
                try saveUsingLegacyKeychain(data, account: account)
                return
            }
            #endif
            throw KeychainError.unhandled(status)
        }
    }

    static func loadPassword(account: String) -> String? {
        if let password = readPassword(useDataProtectionKeychain: true, account: account) {
            return password
        }
        #if targetEnvironment(macCatalyst) || os(macOS)
        return readPassword(useDataProtectionKeychain: false, account: account)
        #else
        return nil
        #endif
    }

    static func deletePassword(account: String = calDAVPasswordAccount) {
        SecItemDelete(deleteQuery(useDataProtectionKeychain: true, account: account) as CFDictionary)
        #if targetEnvironment(macCatalyst) || os(macOS)
        SecItemDelete(deleteQuery(useDataProtectionKeychain: false, account: account) as CFDictionary)
        #endif
    }

    private static func saveUsingDataProtectionKeychain(_ data: Data, account: String) throws {
        let query = deleteQuery(useDataProtectionKeychain: true, account: account)
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unhandled(status)
        }
    }

    #if targetEnvironment(macCatalyst) || os(macOS)
    private static func saveUsingLegacyKeychain(_ data: Data, account: String) throws {
        let query = deleteQuery(useDataProtectionKeychain: false, account: account)
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unhandled(status)
        }
    }
    #endif

    private static func readPassword(
        useDataProtectionKeychain: Bool,
        account: String
    ) -> String? {
        var query = deleteQuery(
            useDataProtectionKeychain: useDataProtectionKeychain,
            account: account
        )
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }
        return password
    }

    private static func deleteQuery(
        useDataProtectionKeychain: Bool,
        account: String
    ) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        #if targetEnvironment(macCatalyst) || os(macOS)
        query[kSecUseDataProtectionKeychain as String] = useDataProtectionKeychain
        #endif
        return query
    }
}

enum KeychainError: LocalizedError {
    case unhandled(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .unhandled(status):
            return "无法安全保存密码（\(status)）"
        }
    }
}
