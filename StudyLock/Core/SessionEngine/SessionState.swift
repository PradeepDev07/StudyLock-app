import Foundation

enum SessionState: String, Codable, CaseIterable, Sendable {
    case idle = "IDLE"
    case configuring = "CONFIGURING"
    case starting = "STARTING"
    case activeLocked = "ACTIVE_LOCKED"
    case expired = "EXPIRED"
    case guardianAuth = "GUARDIAN_AUTH"
    case unlocked = "UNLOCKED"

    var isLocked: Bool {
        switch self {
        case .starting, .activeLocked, .guardianAuth, .expired:
            true
        case .idle, .configuring, .unlocked:
            false
        }
    }

    var isConfigurationEditable: Bool {
        switch self {
        case .idle, .configuring, .unlocked:
            true
        case .starting, .activeLocked, .expired, .guardianAuth:
            false
        }
    }

    var displayTitle: String {
        switch self {
        case .idle: "Ready"
        case .configuring: "Configuring Session"
        case .starting: "Starting Lock"
        case .activeLocked: "Locked"
        case .expired: "Session Completed"
        case .guardianAuth: "Guardian Authorization"
        case .unlocked: "Unlocked"
        }
    }
}
