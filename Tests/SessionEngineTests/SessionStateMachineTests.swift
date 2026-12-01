import XCTest
@testable import StudyLock

final class SessionStateMachineTests: XCTestCase {
    func testInitialStateIsIdleAndEditable() {
        let machine = SessionStateMachine()
        XCTAssertEqual(machine.currentState, .idle)
        XCTAssertFalse(machine.currentState.isLocked)
        XCTAssertTrue(machine.currentState.isConfigurationEditable)
        XCTAssertTrue(machine.history.isEmpty)
    }

    func testHappyPathNormalExpirationAndReset() throws {
        var machine = SessionStateMachine()
        try machine.transition(to: .configuring, reason: "User opened setup")
        try machine.transition(to: .starting, reason: "User tapped start")
        XCTAssertTrue(machine.currentState.isLocked)
        XCTAssertFalse(machine.currentState.isConfigurationEditable)

        try machine.transition(to: .activeLocked, reason: "Lock engaged")
        XCTAssertTrue(machine.currentState.isLocked)
        XCTAssertFalse(machine.currentState.isConfigurationEditable)

        try machine.transition(to: .expired, reason: "Timer reached zero")
        XCTAssertTrue(machine.currentState.isLocked)

        try machine.transition(to: .unlocked, reason: "Session completed normally")
        XCTAssertFalse(machine.currentState.isLocked)
        XCTAssertTrue(machine.currentState.isConfigurationEditable)

        try machine.transition(to: .idle, reason: "Returned to dashboard")
        XCTAssertEqual(machine.history.count, 6)
    }

    func testHappyPathGuardianEarlyUnlock() throws {
        var machine = SessionStateMachine(initialState: .activeLocked)
        try machine.transition(to: .guardianAuth, reason: "Guardian unlock requested")
        XCTAssertTrue(machine.currentState.isLocked)
        XCTAssertFalse(machine.currentState.isConfigurationEditable)

        try machine.transition(to: .unlocked, reason: "Guardian password verified", guardianVerified: true)
        XCTAssertEqual(machine.currentState, .unlocked)
    }

    func testGuardianUnlockWithoutVerificationThrows() throws {
        var machine = SessionStateMachine(initialState: .activeLocked)
        try machine.transition(to: .guardianAuth, reason: "Unlock prompt shown")

        XCTAssertThrowsError(
            try machine.transition(to: .unlocked, reason: "Attempt without auth", guardianVerified: false)
        ) { error in
            XCTAssertEqual(error as? SessionTransitionError, .guardianAuthorizationRequired)
        }
        XCTAssertEqual(machine.currentState, .guardianAuth)
    }

    func testCancelingGuardianAuthReturnsToActiveLocked() throws {
        var machine = SessionStateMachine(initialState: .activeLocked)
        try machine.transition(to: .guardianAuth, reason: "Opened guardian prompt")
        try machine.transition(to: .activeLocked, reason: "User cancelled")
        XCTAssertEqual(machine.currentState, .activeLocked)
    }

    func testInvalidTransitionsFromActiveLockedAreRejected() {
        let disallowedTargets: [SessionState] = [.idle, .configuring, .starting, .activeLocked, .unlocked]
        for target in disallowedTargets {
            var machine = SessionStateMachine(initialState: .activeLocked)
            XCTAssertThrowsError(
                try machine.transition(to: target, reason: "Invalid attempt", guardianVerified: true)
            ) { error in
                XCTAssertEqual(error as? SessionTransitionError, .invalidTransition(from: .activeLocked, to: target))
            }
            XCTAssertEqual(machine.currentState, .activeLocked)
        }
    }

    func testInvalidTransitionsFromStartingAndExpiredAreRejected() {
        var startingMachine = SessionStateMachine(initialState: .starting)
        XCTAssertThrowsError(try startingMachine.transition(to: .unlocked))
        XCTAssertThrowsError(try startingMachine.transition(to: .expired))

        var expiredMachine = SessionStateMachine(initialState: .expired)
        XCTAssertThrowsError(try expiredMachine.transition(to: .activeLocked))
        XCTAssertThrowsError(try expiredMachine.transition(to: .configuring))
    }

    func testInvalidTransitionsMatrixAcrossAllStates() {
        for state in SessionState.allCases {
            let allowed = SessionStateMachine.allowedTransitions[state] ?? []
            for target in SessionState.allCases where !allowed.contains(target) {
                var machine = SessionStateMachine(initialState: state)
                XCTAssertThrowsError(
                    try machine.transition(to: target, reason: "Matrix check", guardianVerified: true),
                    "Expected transition \(state.rawValue) -> \(target.rawValue) to fail"
                ) { error in
                    XCTAssertEqual(error as? SessionTransitionError, .invalidTransition(from: state, to: target))
                }
                XCTAssertEqual(machine.currentState, state)
                XCTAssertTrue(machine.history.isEmpty)
            }
        }
    }

    func testConfigurationCancellationAndRestartFromUnlocked() throws {
        var machine = SessionStateMachine()
        try machine.transition(to: .configuring, reason: "Opened setup")
        try machine.transition(to: .idle, reason: "Cancelled setup")
        XCTAssertEqual(machine.currentState, .idle)

        try machine.transition(to: .starting, reason: "Direct start")
        try machine.transition(to: .configuring, reason: "Backed out before lock")
        XCTAssertEqual(machine.currentState, .configuring)

        try machine.transition(to: .starting, reason: "Confirmed start")
        try machine.transition(to: .activeLocked, reason: "Locked")
        try machine.transition(to: .expired, reason: "Completed")
        try machine.transition(to: .unlocked, reason: "Finished")
        try machine.transition(to: .configuring, reason: "Start another session")
        XCTAssertEqual(machine.currentState, .configuring)
    }

    func testRecoveryStateInitializationAndCompletion() throws {
        let recoveryDate = Date(timeIntervalSince1970: 1_700_001_000)
        var recoveredActive = SessionStateMachine(initialState: .activeLocked)
        XCTAssertTrue(recoveredActive.currentState.isLocked)
        XCTAssertFalse(recoveredActive.currentState.isConfigurationEditable)

        let expiredRecord = try recoveredActive.transition(
            to: .expired,
            reason: "Recovered expired session",
            at: recoveryDate
        )
        XCTAssertEqual(expiredRecord.from, .activeLocked)
        XCTAssertEqual(expiredRecord.to, .expired)
        XCTAssertEqual(expiredRecord.timestamp, recoveryDate)

        try recoveredActive.transition(to: .unlocked, reason: "Acknowledged", at: recoveryDate.addingTimeInterval(5))
        XCTAssertEqual(recoveredActive.currentState, .unlocked)
        XCTAssertEqual(recoveredActive.history.count, 2)
    }
}
