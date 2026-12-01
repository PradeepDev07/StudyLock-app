import Foundation

enum RestrictionLifecycleState: String, Codable, CaseIterable, Sendable {
    case inactive = "INACTIVE"
    case preparing = "PREPARING"
    case awaitingAuthorization = "AWAITING_AUTHORIZATION"
    case activating = "ACTIVATING"
    case active = "ACTIVE"
    case deactivating = "DEACTIVATING"
    case recoveryRequired = "RECOVERY_REQUIRED"
    case failed = "FAILED"

    var displayTitle: String {
        switch self {
        case .inactive: "Inactive"
        case .preparing: "Preparing"
        case .awaitingAuthorization: "Awaiting Authorization"
        case .activating: "Activating"
        case .active: "Active"
        case .deactivating: "Deactivating"
        case .recoveryRequired: "Recovery Required"
        case .failed: "Failed"
        }
    }

    var isEngaged: Bool {
        switch self {
        case .activating, .active, .deactivating, .recoveryRequired:
            true
        case .inactive, .preparing, .awaitingAuthorization, .failed:
            false
        }
    }
}

enum RestrictionTransitionError: Error, Equatable, LocalizedError, Sendable {
    case invalidTransition(from: RestrictionLifecycleState, to: RestrictionLifecycleState)
    case operationAlreadyInProgress(RestrictionLifecycleState)

    var errorDescription: String? {
        switch self {
        case let .invalidTransition(from, to):
            "Invalid restriction state transition from \(from.rawValue) to \(to.rawValue)."
        case let .operationAlreadyInProgress(state):
            "A restriction lifecycle operation is already in progress (\(state.displayTitle))."
        }
    }
}

struct RestrictionTransitionRecord: Equatable, Sendable {
    let from: RestrictionLifecycleState
    let to: RestrictionLifecycleState
    let timestamp: Date
    let reason: String
}

/// Explicit finite state machine governing restriction lifecycle and preventing invalid or concurrent transitions.
struct RestrictionStateMachine: Sendable {
    private(set) var currentState: RestrictionLifecycleState
    private(set) var history: [RestrictionTransitionRecord]

    init(initialState: RestrictionLifecycleState = .inactive) {
        self.currentState = initialState
        self.history = []
    }

    static let allowedTransitions: [RestrictionLifecycleState: Set<RestrictionLifecycleState>] = [
        .inactive: [.preparing, .recoveryRequired],
        .preparing: [.awaitingAuthorization, .activating, .inactive, .failed],
        .awaitingAuthorization: [.activating, .inactive, .failed],
        .activating: [.active, .deactivating, .failed],
        .active: [.deactivating, .recoveryRequired, .failed],
        .deactivating: [.inactive, .recoveryRequired, .failed],
        .recoveryRequired: [.deactivating, .activating, .inactive, .failed],
        .failed: [.preparing, .deactivating, .inactive, .recoveryRequired]
    ]

    func canTransition(to nextState: RestrictionLifecycleState) -> Bool {
        Self.allowedTransitions[currentState]?.contains(nextState) ?? false
    }

    @discardableResult
    mutating func transition(
        to nextState: RestrictionLifecycleState,
        reason: String = "",
        at date: Date = Date()
    ) throws -> RestrictionTransitionRecord {
        guard canTransition(to: nextState) else {
            throw RestrictionTransitionError.invalidTransition(from: currentState, to: nextState)
        }
        let record = RestrictionTransitionRecord(
            from: currentState,
            to: nextState,
            timestamp: date,
            reason: reason
        )
        currentState = nextState
        history.append(record)
        return record
    }
}
