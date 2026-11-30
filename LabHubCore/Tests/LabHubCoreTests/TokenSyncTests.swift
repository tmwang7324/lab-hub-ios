import Foundation
import Testing
@testable import LabHubCore

// Token sync: the token baked into the app (from Secrets.xcconfig) is the source of truth. Whenever
// it differs from the one in the Keychain, the Keychain copy is replaced (a rotated token just works).
// Placeholder tokens only: this repo is public.

private let tokenA = "github_pat_PLACEHOLDER_AAAAAAAAAAAAAAAA"
private let tokenB = "github_pat_PLACEHOLDER_BBBBBBBBBBBBBBBB"

@Suite("Token sync")
struct TokenSyncTests {
    @Test("a bundled token that differs from the stored one replaces it")
    func differentReplaces() async {
        let store = FakeTokenStore(token: tokenA)
        let result = await TokenSync.sync(bundled: tokenB, store: store, log: LogRecorder().log)

        #expect(result == .replaced)
        #expect(store.stored == tokenB)
        #expect(store.calls == [.read, .write(tokenB)])
    }

    @Test("a bundled token with nothing stored is saved")
    func nothingStoredSaves() async {
        let store = FakeTokenStore()
        let result = await TokenSync.sync(bundled: tokenA, store: store, log: LogRecorder().log)

        #expect(result == .saved)
        #expect(store.stored == tokenA)
    }

    @Test("the same token leaves the stored one untouched (no write)")
    func sameUntouched() async {
        let store = FakeTokenStore(token: tokenA)
        let result = await TokenSync.sync(bundled: tokenA, store: store, log: LogRecorder().log)

        #expect(result == .unchanged)
        #expect(store.calls == [.read])
    }

    @Test("an empty bundled token never overwrites the stored one")
    func emptyBundledSkipped() async {
        let store = FakeTokenStore(token: tokenA)
        let result = await TokenSync.sync(bundled: "", store: store, log: LogRecorder().log)

        #expect(result == .noBundledToken)
        #expect(store.stored == tokenA)
        #expect(store.calls.isEmpty)
    }

    @Test("a placeholder or malformed bundled token never overwrites the stored one, and the store is not touched")
    func invalidBundledSkipped() async {
        let invalid = [
            "YOUR_GITHUB_TOKEN",                      // the example file's placeholder
            "github_pat_CHANGEME_AAAAAAAAAAAAAAAA",   // right prefix, placeholder text
            "github_pat_REPLACE_ME_AAAAAAAAAAAAAAA",
            "not-a-token",                            // no known prefix
            "github_pat_short",                       // known prefix, too short
            "   ",                                    // blank
        ]
        for bundled in invalid {
            let store = FakeTokenStore(token: tokenA)
            let recorder = LogRecorder()
            let result = await TokenSync.sync(bundled: bundled, store: store, log: recorder.log)

            #expect(result == .invalidBundledToken, "\(bundled)")
            #expect(store.stored == tokenA)
            #expect(store.calls.isEmpty, "the store should not even be read")
            #expect(!recorder.messages(.error, .config).isEmpty)
            for line in recorder.entries.map(\.message) {
                #expect(!line.contains(bundled.trimmingCharacters(in: .whitespaces)) || bundled.trimmingCharacters(in: .whitespaces).isEmpty,
                        "the log held the bundled value: \(line)")
            }
        }
    }

    @Test("a placeholder bundled token with nothing stored saves nothing")
    func invalidBundledSavesNothing() async {
        let store = FakeTokenStore()
        let result = await TokenSync.sync(bundled: "YOUR_GITHUB_TOKEN", store: store, log: LogRecorder().log)

        #expect(result == .invalidBundledToken)
        #expect(store.stored == nil)
        #expect(store.calls.isEmpty)
    }

    @Test("an empty bundled token is still reported as no bundled token, not as invalid")
    func emptyStaysNoBundledToken() async {
        let result = await TokenSync.sync(bundled: "", store: FakeTokenStore(), log: LogRecorder().log)
        #expect(result == .noBundledToken)
    }

    @Test("a Keychain that can't be read is reported and nothing is written")
    func readFailure() async {
        let store = FakeTokenStore(token: tokenA)
        store.readError = FakeError.keychainLocked
        let recorder = LogRecorder()
        let result = await TokenSync.sync(bundled: tokenB, store: store, log: recorder.log)

        #expect(result == .failed)
        #expect(store.stored == tokenA)
        #expect(!recorder.messages(.error, .config).isEmpty)
    }

    @Test("a Keychain that can't be written is reported and the old token stays")
    func writeFailure() async {
        let store = FakeTokenStore(token: tokenA)
        store.writeError = FakeError.keychainLocked
        let recorder = LogRecorder()
        let result = await TokenSync.sync(bundled: tokenB, store: store, log: recorder.log)

        #expect(result == .failed)
        #expect(store.stored == tokenA)
        #expect(!recorder.messages(.error, .config).isEmpty)
    }

    @Test("logs say only that a token is set, its length and its prefix, never the token")
    func logsHoldNoToken() async {
        for (stored, bundled) in [(tokenA as String?, tokenB), (nil, tokenA), (tokenA, tokenA)] {
            let recorder = LogRecorder()
            let store = FakeTokenStore(token: stored)
            _ = await TokenSync.sync(bundled: bundled, store: store, log: recorder.log)

            let all = recorder.entries.map(\.message)
            #expect(!all.isEmpty)
            for line in all {
                #expect(!line.contains(tokenA) && !line.contains(tokenB))
                #expect(!line.contains("PLACEHOLDER"))
            }
            let joined = all.joined(separator: "\n")
            #expect(joined.contains("length \(bundled.count)"))
            #expect(joined.contains("github_pat_"))
        }
    }

    @Test("failures log no token either")
    func failureLogsHoldNoToken() async {
        let recorder = LogRecorder()
        let store = FakeTokenStore(token: tokenA)
        store.writeError = FakeError.keychainLocked
        _ = await TokenSync.sync(bundled: tokenB, store: store, log: recorder.log)

        for line in recorder.entries.map(\.message) {
            #expect(!line.contains("PLACEHOLDER"))
        }
    }
}
