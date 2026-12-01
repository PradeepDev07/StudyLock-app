import XCTest
@testable import StudyLock

final class RestrictionStateMachineAndCapabilityTests: XCTestCase {
    func testRestrictionStateMachineValidAndInvalidTransitionsMatrix() throws {
        var machine = RestrictionStateMachine()
        XCTAssertEqual(machine.currentState, .inactive)

        try machine.transition(to: .preparing, reason: "Start")
        try machine.transition(to: .awaitingAuthorization, reason: "Need consent")
        try machine.transition(to: .activating, reason: "Granted")
        try machine.transition(to: .active, reason: "Engaged")
        try machine.transition(to: .deactivating, reason: "Completed")
        try machine.transition(to: .inactive, reason: "Restored")
        XCTAssertEqual(machine.history.count, 6)

        for state in RestrictionLifecycleState.allCases {
            let allowed = RestrictionStateMachine.allowedTransitions[state] ?? []
            for target in RestrictionLifecycleState.allCases where !allowed.contains(target) {
                var invalidMachine = RestrictionStateMachine(initialState: state)
                XCTAssertThrowsError(try invalidMachine.transition(to: target)) { error in
                    XCTAssertEqual(error as? RestrictionTransitionError, .invalidTransition(from: state, to: target))
                }
            }
        }
    }

    func testCapabilityInspectorTruthfullyReportsSupportedAndUnsupportedAPIs() {
        let unsandboxedAuthorized = RestrictionCapabilityInspector.inspect(
            probe: RuntimeEnvironmentProbe(isSandboxed: false, isWebKitAvailable: true, osVersionString: "macOS 26.6"),
            appGuardAuthorization: .authorized,
            isBrowserActive: true,
            isAppGuardActive: true,
            isKioskActive: false
        )

        XCTAssertEqual(
            unsandboxedAuthorized.first(where: { $0.kind == .studyBrowserWebsiteRestriction })?.status,
            .active
        )
        XCTAssertEqual(
            unsandboxedAuthorized.first(where: { $0.kind == .unsandboxedAppGuard })?.status,
            .active
        )
        XCTAssertEqual(
            unsandboxedAuthorized.first(where: { $0.kind == .systemWideAppShielding })?.status,
            .unsupported
        )
        XCTAssertEqual(
            unsandboxedAuthorized.first(where: { $0.kind == .systemWideWebsiteShielding })?.status,
            .requiresEntitlement
        )

        let sandboxed = RestrictionCapabilityInspector.inspect(
            probe: RuntimeEnvironmentProbe(isSandboxed: true, isWebKitAvailable: true, osVersionString: "macOS 26.6"),
            appGuardAuthorization: .authorized
        )
        XCTAssertEqual(
            sandboxed.first(where: { $0.kind == .unsandboxedAppGuard })?.status,
            .requiresEntitlement
        )
    }

    @MainActor
    func testAuthorizationManagerGrantDenyRevokeAndPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockAuthTests-\(UUID().uuidString)", isDirectory: true)
        let authURL = tempDir.appendingPathComponent("restriction_authorization.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = FileAuthorizationStore(fileURL: authURL)
        let probe = RuntimeEnvironmentProbe(isSandboxed: false, isWebKitAvailable: true, osVersionString: "macOS 26")
        let manager = RestrictionAuthorizationManager(store: store, probe: probe)

        XCTAssertEqual(manager.appGuardAuthorization, .notDetermined)
        XCTAssertTrue(manager.shouldAutomaticallyPrompt(for: .balancedStudy))

        manager.denyAppGuardAuthorization()
        XCTAssertEqual(manager.appGuardAuthorization, .denied)
        XCTAssertFalse(manager.shouldAutomaticallyPrompt(for: .balancedStudy))

        manager.resetForRetry()
        XCTAssertTrue(manager.isPresentingAuthorizationPrompt)
        manager.grantAppGuardAuthorization()
        XCTAssertEqual(manager.appGuardAuthorization, .authorized)

        // Persisted across fresh instance
        let reloaded = RestrictionAuthorizationManager(store: store, probe: probe)
        XCTAssertEqual(reloaded.appGuardAuthorization, .authorized)

        var revokedCallbackFired = false
        reloaded.onAuthorizationRevoked = { revokedCallbackFired = true }
        reloaded.revokeAppGuardAuthorization()
        XCTAssertEqual(reloaded.appGuardAuthorization, .revoked)
        XCTAssertTrue(revokedCallbackFired)
    }
}
