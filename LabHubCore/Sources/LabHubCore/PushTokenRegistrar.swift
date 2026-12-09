// Push token registration (#19, ADR 0002 and 0003).
//
// The app writes its device token, the Live Activity push-to-start and update tokens, and the phone state
// to the vault repo's Actions variables whenever they change, so pushes keep working after a reinstall.
// A variable is updated (PATCH) when it exists and created (POST) when GitHub says 404. A value that has
// not changed since the last good write is not sent again: the registrar remembers a SHA-256 digest of
// each written value (never the value) in a `RegisteredValueStore`.
//
// Logging (Logging.swift rules): everything goes under `push`, with the variable's name and an HTTP status
// only. A token value or the phone state's contents are never logged.
//
// The transport follows the feed transport's style: an HTTP error is a returned status, only a network
// failure throws.

import CryptoKit
import Foundation

// MARK: - Variables

/// A repo Actions variable the vault's workflows read (names fixed by #12).
public enum PushVariable: String, CaseIterable, Sendable {
    case deviceToken = "APNS_DEVICE_TOKEN"
    case environment = "APNS_ENV"
    case pushToStartToken = "LA_PUSH_TO_START_TOKEN"
    case updateToken = "LA_UPDATE_TOKEN"
    case phoneState = "LA_PHONE_STATE"

    /// The `gh` command that sets this variable by hand. `value` is shown inside single quotes, escaped for
    /// the shell; without one a `<value>` placeholder stands in.
    public func ghCommand(value: String?) -> String {
        let body = (value ?? "<value>").replacingOccurrences(of: "'", with: "'\\''")
        return "gh variable set \(rawValue) --repo \(VariablesRequest.repository) --body '\(body)'"
    }
}

/// Which APNs server the device token belongs to.
public enum PushEnvironment: String, Sendable {
    case sandbox
    case production
}

/// How a variable was written.
public enum VariableWrite: String, Sendable {
    /// PATCH: the variable exists.
    case update = "PATCH"
    /// POST: it doesn't yet.
    case create = "POST"
}

public enum RegistrationResult: Equatable, Sendable {
    public enum Failure: Equatable, Sendable {
        case status(Int)
        case network
    }

    case created
    case updated
    /// The value is what was last written, so nothing was sent.
    case unchanged
    case failed(Failure)
}

// MARK: - Protocols

/// Writes one repo variable. Returns the HTTP status; throws only when the network itself fails.
public protocol VariablesTransport: Sendable {
    func send(_ write: VariableWrite, name: String, value: String) async throws -> Int
}

/// What the registrar remembers between launches: a digest per variable name, never a value.
public protocol RegisteredValueStore: Sendable {
    func load() -> [String: String]
    func save(_ digests: [String: String])
}

// MARK: - The request

/// The shape of a variables request, and the one place that knows it.
public enum VariablesRequest {
    public static let repository = "tmwang7324/Obsidian-Notes"
    public static let defaultBaseURL = URL(string: "https://api.github.com")!

    public static func urlRequest(token: String, write: VariableWrite, name: String, value: String,
                                  baseURL: URL = defaultBaseURL) -> URLRequest {
        var url = baseURL.appending(path: "repos/\(repository)/actions/variables")
        if write == .update { url.append(path: name) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = write.rawValue
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Safe: a dictionary of two strings always serialises.
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["name": name, "value": value], options: [.sortedKeys])
        return request
    }
}

/// The real network: the GitHub token is read from the Keychain on every send.
public struct URLSessionVariablesTransport: VariablesTransport {
    private let tokenProvider: @Sendable () async throws -> String?
    private let baseURL: URL
    private let session: URLSession
    private let log: LabHubLog

    public init(tokenStore: any TokenStore, baseURL: URL = VariablesRequest.defaultBaseURL,
                session: URLSession = URLSession(configuration: .ephemeral), log: LabHubLog = .shared) {
        self.tokenProvider = { try await tokenStore.read() }
        self.baseURL = baseURL
        self.session = session
        self.log = log
    }

    public func send(_ write: VariableWrite, name: String, value: String) async throws -> Int {
        let token: String?
        do {
            token = try await tokenProvider()
        } catch {
            log.error(.push, "variable \(name) not sent: could not read the token (\(type(of: error)))")
            throw error
        }
        guard let token, !token.isEmpty else {
            log.warning(.push, "variable \(name) not sent: no token is stored; answering 401")
            return 401
        }
        let request = VariablesRequest.urlRequest(token: token, write: write, name: name, value: value, baseURL: baseURL)
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return http.statusCode
        } catch {
            log.warning(.push, "variable \(name) request failed: \((error as? URLError)?.code.rawValue.description ?? "not a URL error")")
            throw error
        }
    }
}

// MARK: - The registrar

public actor PushTokenRegistrar {
    private let transport: any VariablesTransport
    private let memory: any RegisteredValueStore
    private let log: LabHubLog
    private var digests: [String: String]
    /// The last queued write for each variable; writes to different variables can run independently.
    private struct PendingWrite {
        let id: UUID
        let digest: String
        let task: Task<RegistrationResult, Never>
    }
    private var inFlight: [String: PendingWrite] = [:]

    public init(transport: any VariablesTransport, memory: any RegisteredValueStore, log: LabHubLog = .shared) {
        self.transport = transport
        self.memory = memory
        self.log = log
        self.digests = memory.load()
    }

    /// Lowercase hex of token bytes, the form APNs and the vault's `feed_changed_push.py` expect.
    public static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Writes the device token and the APNs environment beside it.
    @discardableResult
    public func registerDeviceToken(_ token: Data, environment: PushEnvironment) async -> [PushVariable: RegistrationResult] {
        let device = await register(.deviceToken, value: Self.hex(token))
        let env = await register(.environment, value: environment.rawValue)
        return [.deviceToken: device, .environment: env]
    }

    @discardableResult
    public func registerPushToStartToken(_ token: Data) async -> RegistrationResult {
        await register(.pushToStartToken, value: Self.hex(token))
    }

    @discardableResult
    public func registerUpdateToken(_ token: Data) async -> RegistrationResult {
        await register(.updateToken, value: Self.hex(token))
    }

    /// Writes the phone state for the vault Action (`LA_PHONE_STATE`).
    @discardableResult
    public func report(phoneState: LiveActivityPhoneState) async -> RegistrationResult {
        await register(.phoneState, value: String(decoding: phoneState.jsonData(), as: UTF8.self))
    }

    /// Writes one variable unless its value is what was last written.
    @discardableResult
    public func register(_ variable: PushVariable, value: String) async -> RegistrationResult {
        let name = variable.rawValue
        let digest = Self.digest(value)
        if let pending = inFlight[name], pending.digest == digest {
            let result = await pending.task.value
            if case .failed = result { return result }
            log.debug(.push, "variable \(name): unchanged, not sent")
            return .unchanged
        }
        if inFlight[name] == nil, digests[name] == digest {
            log.debug(.push, "variable \(name): unchanged, not sent")
            return .unchanged
        }
        let previous = inFlight[name]?.task
        let id = UUID()
        let task = Task {
            if let previous { _ = await previous.value }
            return await self.write(name: name, value: value, digest: digest)
        }
        inFlight[name] = PendingWrite(id: id, digest: digest, task: task)
        let result = await task.value
        if inFlight[name]?.id == id { inFlight[name] = nil }
        return result
    }

    private func write(name: String, value: String, digest: String) async -> RegistrationResult {
        var result = RegistrationResult.updated
        do {
            var status = try await transport.send(.update, name: name, value: value)
            if status == 404 {
                status = try await transport.send(.create, name: name, value: value)
                result = .created
            }
            guard (200..<300).contains(status) else {
                log.warning(.push, "variable \(name): GitHub answered \(status); will try again next time")
                return .failed(.status(status))
            }
        } catch {
            log.warning(.push, "variable \(name): network failure; will try again next time")
            return .failed(.network)
        }
        digests[name] = digest
        memory.save(digests)
        log.info(.push, "variable \(name): \(result == .created ? "created" : "updated")")
        return result
    }
}

// MARK: - Feed-changed push

/// Reads the vault's feed-changed push (`feed_changed_push.py`): `{"aps": {"content-available": 1},
/// "lab_hub": "feed_changed"}`. It carries no plan data, only the signal to fetch again.
public enum FeedChangedPush {
    public static func trigger(for userInfo: [AnyHashable: Any]) -> RefreshTrigger? {
        (userInfo["lab_hub"] as? String) == "feed_changed" ? .feedChangedPush : nil
    }
}
