// The app's side of push token registration: holds the current token values for the Config section and
// hands each change to `PushTokenRegistrar`. Logs through LabHubLog under `push`, never a token value.
//
// Calls from elsewhere:
//   - AppDelegate forwards device registration results, Live Activity tokens, and phone states.

import Foundation
import LabHubCore
import Observation

/// One line of the Config section.
struct PushTokenRow: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case written
        case failed(String)
    }

    let variable: PushVariable
    let value: String?
    let status: Status
    var id: String { variable.rawValue }
}

@MainActor
@Observable
final class PushTokenCenter {
    static let shared = PushTokenCenter()

    private(set) var rows: [PushTokenRow] = PushVariable.allCases.map { PushTokenRow(variable: $0, value: nil, status: .waiting) }

    @ObservationIgnored private let registrar: PushTokenRegistrar
    @ObservationIgnored private let log: LabHubLog

    init(log: LabHubLog = .shared) {
        let config = LabHubStores.configValues()
        self.log = log
        self.registrar = PushTokenRegistrar(
            transport: URLSessionVariablesTransport(tokenStore: LabHubStores.tokenStore(config: config, log: log), log: log),
            memory: UserDefaultsRegisteredValueStore(), log: log)
    }

    /// Matches the development APNs entitlement in project.yml for every build configuration.
    static var environment: PushEnvironment {
        .sandbox
    }

    func deviceToken(_ token: Data) async {
        let results = await registrar.registerDeviceToken(token, environment: Self.environment)
        show(.deviceToken, PushTokenRegistrar.hex(token), results[.deviceToken])
        show(.environment, Self.environment.rawValue, results[.environment])
    }

    func pushToStartToken(_ token: Data) async {
        show(.pushToStartToken, PushTokenRegistrar.hex(token), await registrar.registerPushToStartToken(token))
    }

    func updateToken(_ token: Data) async {
        show(.updateToken, PushTokenRegistrar.hex(token), await registrar.registerUpdateToken(token))
    }

    /// The phone state from `LiveActivityHost.phoneStates` (after every refresh and on activity events).
    /// Unchanged states are not rewritten.
    func phoneState(_ state: LiveActivityPhoneState) async {
        show(.phoneState, String(decoding: state.jsonData(), as: UTF8.self), await registrar.report(phoneState: state))
    }

    func registrationFailed(_ error: any Error) {
        log.warning(.push, "iOS could not register for remote notifications (\(type(of: error)))")
    }

    private func show(_ variable: PushVariable, _ value: String, _ result: RegistrationResult?) {
        let status: PushTokenRow.Status
        switch result {
        case .created, .updated, .unchanged: status = .written
        case .failed(.status(let code)): status = .failed("GitHub answered \(code)")
        case .failed(.network): status = .failed("no network")
        case nil: status = .waiting
        }
        guard let index = rows.firstIndex(where: { $0.variable == variable }) else { return }
        rows[index] = PushTokenRow(variable: variable, value: value, status: status)
    }
}
