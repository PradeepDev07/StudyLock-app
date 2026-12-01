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
}
