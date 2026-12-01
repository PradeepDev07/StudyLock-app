import Foundation

enum SessionEngineError: Error, Equatable, LocalizedError, Sendable {
    case invalidConfiguration([String])
    case conflictingActiveSession
    case persistenceFailed(String)
    case snapshotFailed(String)
    case noActiveSession
    case invalidStateTransition(String)
    case recoveryFailed(String)
    case restrictionAuthorizationRequired(String)
    case restrictionActivationFailed(String)
    case restrictionDeactivationFailed(String)
    case guardianAuthorizationRequired
    case integrityVerificationFailed(String)

    var errorDescription: String? {
        switch self {
        case let .invalidConfiguration(errors):
            errors.joined(separator: " ")
        case .conflictingActiveSession:
            "A study session is already active. Complete or end the current session before starting another."
        case let .persistenceFailed(detail):
            "Failed to persist session data: \(detail)"
        case let .snapshotFailed(detail):
            "Failed to persist active session recovery snapshot: \(detail)"
        case .noActiveSession:
            "There is no active study session."
        case let .invalidStateTransition(detail):
            detail
        case let .recoveryFailed(detail):
            "Session recovery failed: \(detail)"
        case let .restrictionAuthorizationRequired(detail):
            detail
        case let .restrictionActivationFailed(detail):
            "Failed to activate session restrictions: \(detail)"
        case let .restrictionDeactivationFailed(detail):
            "Session ended, but restriction cleanup failed: \(detail)"
        case .guardianAuthorizationRequired:
            "Guardian authorization is required to perform this action during a protected session."
        case let .integrityVerificationFailed(detail):
            "Session integrity verification failed: \(detail)"
        }
    }
}
