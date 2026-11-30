// Keeps the stored GitHub token in step with the one bundled into the app. See ADR 0002.

import Foundation

/// The token baked into the app (from `Secrets.xcconfig`) is the source of truth: when it differs from
/// the one in the token store, the stored one is replaced, so a rotated token needs only a rebuild.
///
/// Logs say only that a token is set, how long it is and what it starts with (Logging.swift, rule 2).
public enum TokenSync {
    public enum Result: Equatable, Sendable {
        /// Nothing was stored; the bundled token was saved.
        case saved
        /// A different token was stored; it was replaced.
        case replaced
        /// The stored token already matched; nothing was written.
        case unchanged
        /// The bundled token is empty (a config problem, not a sync problem); nothing was touched.
        case noBundledToken
        /// The bundled token is a placeholder or malformed, as `AppConfig` judges it (still the example
        /// value, no known prefix, too short, blank). Another config problem; the token store is not
        /// touched, so a good stored token survives a build made with an unfilled `Secrets.xcconfig`.
        case invalidBundledToken
        /// The token store could not be read or written; the stored token is as it was.
        case failed
    }

    public static func sync(bundled: String, store: any TokenStore, log: LabHubLog = .shared) async -> Result {
        guard !bundled.isEmpty else {
            log.error(.config, "token sync skipped: the bundled token is empty")
            return .noBundledToken
        }
        if let reason = invalidReason(of: bundled) {
            log.error(.config, "token sync skipped: the bundled token is \(reason); the stored token is untouched")
            return .invalidBundledToken
        }

        let stored: String?
        do {
            stored = try await store.read()
        } catch {
            log.error(.config, "token sync failed: could not read the stored token (\(type(of: error)))")
            return .failed
        }

        if stored == bundled {
            log.info(.config, "token sync: stored token already matches the bundled token (\(describe(bundled)))")
            return .unchanged
        }

        do {
            try await store.write(bundled)
        } catch {
            log.error(.config, "token sync failed: could not write the bundled token (\(describe(bundled)); \(type(of: error)))")
            return .failed
        }

        if let stored {
            log.info(.config, "token sync: stored token (\(describe(stored))) replaced by bundled token (\(describe(bundled)))")
            return .replaced
        }
        log.info(.config, "token sync: no stored token; saved the bundled token (\(describe(bundled)))")
        return .saved
    }

    /// Why `AppConfig` would reject this as the GitHub token, in words safe for the log (never the value),
    /// or `nil` when it is usable. Asks `AppConfig.validate` rather than repeating its rules; the quiet
    /// log keeps its per-key lines (it also reports the other keys as missing) out of the output.
    private static func invalidReason(of token: String) -> String? {
        let quiet = LabHubLog(sinks: [])
        let issue = AppConfig.validate([AppConfig.Key.githubToken.rawValue: token], log: quiet)
            .first { $0.key == .githubToken }
        switch issue?.reason {
        case .missing: return "blank"
        case .placeholder: return "still a placeholder"
        case .malformed: return "malformed (\(describe(token)))"
        case nil: return nil
        }
    }

    /// A token for the log: that it is set, its length and its known prefix. Never the value.
    static func describe(_ token: String) -> String {
        let prefix = AppConfig.tokenPrefixes.first(where: token.hasPrefix) ?? "?"
        return "set, length \(token.count), starts with \(prefix)"
    }
}
