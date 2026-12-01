import Foundation

enum SessionTransitionError: Error, Equatable, Sendable, LocalizedError {
    case invalidTransition(from: SessionState, to: SessionState)
    case guardianAuthorizationRequired

    var errorDescription: String? {
        switch self {
        case let .invalidTransition(from, to):
            "Invalid session state transition from \(from.rawValue) to \(to.rawValue)."
        case .guardianAuthorizationRequired:
            "Guardian authorization is required to unlock an active session early."
        }
    }
}

struct SessionTransitionRecord: Equatable, Sendable {
    let from: SessionState
    let to: SessionState
    let timestamp: Date
    let reason: String
}

/// Explicit finite state machine governing all StudyLock session lifecycle transitions.
struct SessionStateMachine: Sendable {
    private(set) var currentState: SessionState
    private(set) var history: [SessionTransitionRecord]

    init(initialState: SessionState = .idle) {
        self.currentState = initialState
        self.history = []
    }

    static let allowedTransitions: [SessionState: Set<SessionState>] = [
        .idle: [.configuring, .starting],
        .configuring: [.idle, .starting],
        .starting: [.configuring, .activeLocked],
        .activeLocked: [.expired, .guardianAuth],
        .expired: [.unlocked],
        .guardianAuth: [.activeLocked, .unlocked],
        .unlocked: [.idle, .configuring]
    ]

    func canTransition(to nextState: SessionState) -> Bool {
        Self.allowedTransitions[currentState]?.contains(nextState) ?? false
    }

    @discardableResult
    mutating func transition(
        to nextState: SessionState,
        reason: String = "",
        at date: Date = Date(),
        guardianVerified: Bool = false
    ) throws -> SessionTransitionRecord {
        guard canTransition(to: nextState) else {
            throw SessionTransitionError.invalidTransition(from: currentState, to: nextState)
        }

        // Early unlock from guardianAuth strictly requires verified guardian authorization.
        if currentState == .guardianAuth && nextState == .unlocked && !guardianVerified {
            throw SessionTransitionError.guardianAuthorizationRequired
        }

        let record = SessionTransitionRecord(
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
