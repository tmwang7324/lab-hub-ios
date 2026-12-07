// Remembers which push values were last written to the vault repo, as digests (never the values), so a
// relaunch doesn't write them again.

import Foundation
import LabHubCore

struct UserDefaultsRegisteredValueStore: RegisteredValueStore, @unchecked Sendable {
    // UserDefaults is documented thread-safe.
    private let defaults: UserDefaults
    private let key = "labhub.push.registeredDigests"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> [String: String] {
        defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    func save(_ digests: [String: String]) {
        defaults.set(digests, forKey: key)
    }
}
