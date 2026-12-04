// How the app and the widget extension find the same Keychain item and the same cache file.
// Both targets read the same two Info.plist keys (APP_GROUP_ID, KEYCHAIN_ACCESS_GROUP), which come from
// Config/Secrets.xcconfig through project.yml. Never logs a token or plan text.

import Foundation
import LabHubCore

enum LabHubStores {
    /// The Keychain item's service name. The widget must use the same one to read the token.
    static let keychainService = "com.labhub.github-token"

    /// The Secrets.xcconfig values this bundle's Info.plist carries, under `AppConfig.Key` names.
    /// The widget's plist has no token, so `GITHUB_TOKEN` is absent there.
    static func configValues(in bundle: Bundle = .main) -> [String: String] {
        var values: [String: String] = [:]
        for key in AppConfig.Key.allCases {
            if let value = bundle.object(forInfoDictionaryKey: key.rawValue) as? String {
                values[key.rawValue] = value
            }
        }
        return values
    }

    /// The Keychain store both targets read the token from.
    static func tokenStore(config: [String: String], log: LabHubLog = .shared) -> KeychainTokenStore {
        let group = config[AppConfig.Key.keychainGroup.rawValue].flatMap { $0.isEmpty ? nil : $0 }
        return KeychainTokenStore(service: keychainService, accessGroup: group, log: log)
    }

    /// The App Group container, where `feed-cache.json` lives. When the group is unusable (a placeholder
    /// value, or no entitlement) the app still runs from a private folder and says so in the log; the
    /// widget then won't see the same file, and the cache row on the app screen shows which path is in use.
    static func cacheDirectory(config: [String: String], log: LabHubLog = .shared) -> URL {
        if let group = config[AppConfig.Key.appGroup.rawValue],
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return url
        }
        let fallback = URL.applicationSupportDirectory.appending(path: "LabHubFallbackCache", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        log.error(.cache, "the App Group container is unavailable; using a private folder, so the widget can't share the cache")
        return fallback
    }

    /// Where the cached feed file is.
    static func cacheFileURL(directory: URL) -> URL {
        directory.appending(path: AppGroupFeedCache.fileName)
    }
}
