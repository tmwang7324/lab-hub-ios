// The GitHub token in the Keychain, shared by the app and the widget through a Keychain access
// group (ADR 0001). One generic-password item per (service, account).
//
// Logs say that something happened and with which status code, never the token (logging rule 2).
// They use the `config` category: the token is configuration, and there is no keychain category.

import Foundation
import Security

public struct KeychainTokenStore: TokenStore {
    /// A Keychain call that did not succeed. `status` is the `OSStatus` (e.g. -34018 is a missing entitlement).
    public struct KeychainError: Error, Equatable, CustomStringConvertible {
        public let status: OSStatus
        public var description: String {
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown"
            return "Keychain error \(status): \(message)"
        }
    }

    public let service: String
    private let account: String
    private let accessGroup: String?
    private let log: LabHubLog

    /// - Parameters:
    ///   - service: the item's service name, e.g. `com.labhub.github-token`.
    ///   - accessGroup: the shared Keychain access group, e.g. `<TeamID>.com.labhub.shared`. Pass
    ///     `nil` where no entitlement exists (an unsigned `swift test` run).
    public init(service: String, account: String = "github-token", accessGroup: String?, log: LabHubLog = .shared) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
        self.log = log
    }

    /// The attributes that identify the item.
    private var identity: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
            // On macOS an access group only exists in the data protection keychain (iOS always uses it).
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    public func read() async throws -> String? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
                log.error(.config, "Keychain item holds something that is not UTF-8 text")
                throw KeychainError(status: errSecDecode)
            }
            log.debug(.config, "token read from the Keychain")
            return token
        case errSecItemNotFound:
            log.debug(.config, "no token in the Keychain")
            return nil
        default:
            log.error(.config, "Keychain read failed with status \(status)")
            throw KeychainError(status: status)
        }
    }

    /// Stores the token, replacing the one already there.
    public func write(_ token: String) async throws {
        let data = Data(token.utf8)
        let update = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch update {
        case errSecSuccess:
            log.info(.config, "token replaced in the Keychain")
        case errSecItemNotFound:
            var item = identity
            item[kSecValueData as String] = data
            // The widget may run while the phone is locked, after the first unlock since boot.
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let add = SecItemAdd(item as CFDictionary, nil)
            guard add == errSecSuccess else {
                log.error(.config, "Keychain add failed with status \(add)")
                throw KeychainError(status: add)
            }
            log.info(.config, "token saved to the Keychain")
        default:
            log.error(.config, "Keychain update failed with status \(update)")
            throw KeychainError(status: update)
        }
    }

    /// Removes the item. Deleting nothing is fine. Not part of `TokenStore`; tests use it to clean up.
    public func delete() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            log.error(.config, "Keychain delete failed with status \(status)")
            throw KeychainError(status: status)
        }
    }

    /// How many items match this service and account (tests check a second write replaces, not adds).
    func itemCount() throws -> Int {
        var query = identity
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return 0 }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return (result as? [[String: Any]])?.count ?? 0
    }
}
