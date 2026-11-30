import Foundation
import Security
import Testing
@testable import LabHubCore

// KeychainTokenStore against the real Keychain on this Mac, under a test-only service that each
// test removes afterwards. The access group is nil here: an access group needs the app's
// entitlements, which an unsigned `swift test` run does not have. The app passes its shared group.

@Suite("KeychainTokenStore")
struct KeychainTokenStoreTests {
    private func makeStore(_ recorder: LogRecorder = LogRecorder()) -> KeychainTokenStore {
        KeychainTokenStore(service: "com.labhub.core.tests.\(UUID().uuidString)", accessGroup: nil, log: recorder.log)
    }

    @Test("an empty Keychain reads as no token")
    func keychainReadsNilWhenEmpty() async throws {
        let store = makeStore()
        defer { try? store.delete() }

        #expect(try await store.read() == nil)
    }

    @Test("the Keychain store reads back what it wrote")
    func keychainReadsWhatItWrote() async throws {
        let store = makeStore()
        defer { try? store.delete() }

        try await store.write("ghp_FAKE_first_token")

        #expect(try await store.read() == "ghp_FAKE_first_token")
    }

    @Test("writing again replaces the one item")
    func keychainWriteReplacesTheItem() async throws {
        let store = makeStore()
        defer { try? store.delete() }

        try await store.write("ghp_FAKE_first_token")
        try await store.write("ghp_FAKE_second_token")

        #expect(try await store.read() == "ghp_FAKE_second_token")
        #expect(try store.itemCount() == 1)
    }

    @Test("a second store with the same service sees the token, a different service does not")
    func keychainItemIsPerService() async throws {
        let first = makeStore()
        let other = makeStore()
        defer { try? first.delete(); try? other.delete() }

        try await first.write("ghp_FAKE_shared_token")

        #expect(try await KeychainTokenStore(service: first.service, accessGroup: nil, log: LogRecorder().log).read()
            == "ghp_FAKE_shared_token")
        #expect(try await other.read() == nil)
    }

    @Test("delete removes the item, and deleting nothing is fine")
    func keychainDeleteRemovesTheItem() async throws {
        let store = makeStore()
        try await store.write("ghp_FAKE_first_token")

        try store.delete()
        try store.delete()

        #expect(try await store.read() == nil)
    }

    @Test("a refused Keychain call throws an error naming the status")
    func keychainThrowsOnFailure() async throws {
        // An access group this unsigned process may not use makes the Keychain refuse the call.
        let store = KeychainTokenStore(service: "com.labhub.core.tests.\(UUID().uuidString)",
                                       accessGroup: "ABCDE12345.com.labhub.not-a-real-group", log: LogRecorder().log)
        defer { try? store.delete() }

        await #expect(throws: KeychainTokenStore.KeychainError.self) { try await store.write("ghp_FAKE_token") }
    }

    @Test("nothing logs the token")
    func keychainLogsNoToken() async throws {
        let recorder = LogRecorder()
        let store = makeStore(recorder)
        defer { try? store.delete() }
        let token = "ghp_FAKE_SECRET_should_never_be_logged"

        _ = try await store.read()
        try await store.write(token)
        try await store.write(token + "2")
        _ = try await store.read()

        #expect(!recorder.entries.isEmpty)
        for entry in recorder.entries {
            #expect(!entry.message.contains("ghp_"))
            #expect(!entry.message.contains("SECRET"))
            #expect(entry.category == .config)
        }
    }
}
