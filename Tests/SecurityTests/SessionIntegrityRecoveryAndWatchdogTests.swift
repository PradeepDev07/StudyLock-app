import SwiftData
import XCTest
@testable import StudyLock

@MainActor
private final class MockUncertainProvider: RestrictionProvider {
    let providerID = "mock_uncertain_provider"
    var isActive: Bool = false
    var simulatedHealth: ProviderHealthStatus = .active

    func isApplicable(for policy: RestrictionPolicy) -> Bool { true }

    func activate(using snapshot: EnvironmentSnapshot) throws -> ProviderActivationResult {
        isActive = true
        return ProviderActivationResult(providerID: providerID, isActive: simulatedHealth == .active, detail: "Mock")
    }

    func deactivate() throws {
        isActive = false
    }

    func healthStatus() -> ProviderHealthStatus {
        simulatedHealth
    }
}

final class SessionIntegrityRecoveryAndWatchdogTests: XCTestCase {
    @MainActor
    func testSignedSnapshotVerificationDetectsTamperingAndPreventsBypass() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockIntegrityTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let snapshotURL = tempDir.appendingPathComponent("active_session.json")
        let restrictionURL = tempDir.appendingPathComponent("restriction_state.json")
        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000), continuousUptimeSeconds: 1_000, bootSessionID: "BOOT-1")
        let auditLog = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: tempDir.appendingPathComponent("audit.json"))

        let container = try PersistenceContainer.makeContainer(inMemory: false, storeURL: tempDir.appendingPathComponent("StudyLock.store"))
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL, integrityService: integrity)
        let recoveryStore = RestrictionRecoveryStore(fileURL: restrictionURL, integrityService: integrity)

        let guardian = GuardianAuthorizationService(
            keychain: keychain,
            rateLimiter: AuthorizationRateLimiter(clock: clock, integrityService: integrity, fileURL: tempDir.appendingPathComponent("rl.json")),
            auditLog: auditLog,
            integrityService: integrity,
            iterations: 10_000
        )
        let recoveryKey = try guardian.beginSetup(password: "GuardianLock123!", confirmPassword: "GuardianLock123!")
        guardian.confirmRecoveryKeySaved()
        try guardian.completeSetupVerification(enteredRecoveryKey: recoveryKey)

        let restrictionEngine = RestrictionEngine(
            browserController: BrowserController(),
            appRestrictionProvider: nil,
            recoveryStore: recoveryStore,
            auditLog: auditLog
        )

        let engine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine,
            integrityService: integrity,
            guardianService: guardian,
            auditLog: auditLog
        )

        let draft = SessionConfigurationDraft(
            name: "Protected Integrity Session",
            durationMinutes: 30,
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            restrictionPolicy: .browserFocusedStudy
        )
        let record = try engine.startSession(from: draft)
        XCTAssertEqual(engine.integrityStatus, .verified)

        // Attempting early cancellation without verified Guardian outcome is blocked
        XCTAssertThrowsError(try engine.cancelActiveSession(guardianOutcome: nil)) { error in
            XCTAssertEqual(error as? SessionEngineError, .guardianAuthorizationRequired)
        }
        XCTAssertTrue(engine.hasActiveSession)

        // Tamper with active_session.json on disk (change durationSeconds while keeping valid JSON)
        let rawJSON = try String(contentsOf: snapshotURL, encoding: .utf8)
        let tamperedJSON = rawJSON.replacingOccurrences(of: "\"durationSeconds\" : 1800", with: "\"durationSeconds\" : 10")
        XCTAssertNotEqual(tamperedJSON, rawJSON)
        try tamperedJSON.write(to: snapshotURL, atomically: true, encoding: .utf8)

        if case .integrityFailed = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            // Expected detection
        } else {
            XCTFail("Expected .integrityFailed when signed snapshot was modified")
        }

        // Relaunch recovery detects integrity failure, keeps SwiftData active session locked, and marks restrictions UNCERTAIN
        let engine2 = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine,
            integrityService: integrity,
            guardianService: guardian,
            auditLog: auditLog
        )
        let outcome = engine2.recoverOnLaunch()
        XCTAssertEqual(outcome, .restoredActive(sessionID: record.sessionID))
        XCTAssertTrue(engine2.hasActiveSession)
        if case .failed = engine2.integrityStatus {
            // Expected
        } else {
            XCTFail("Expected .failed integrityStatus on tampered recovery")
        }
        XCTAssertEqual(restrictionEngine.currentState, .uncertain)

        // User can re-engage restrictions or reset with verified Guardian authorization
        let authOutcome = try guardian.verifyForProtectedAction(.endSessionEarly, password: "GuardianLock123!", sessionID: record.sessionID)
        try engine2.cancelActiveSession(guardianOutcome: authOutcome)
        XCTAssertFalse(engine2.hasActiveSession)
        XCTAssertEqual(restrictionEngine.currentState, .inactive)
    }

    @MainActor
    func testProviderUnhealthyTriggersUncertainStateRatherThanFakeActive() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockUncertainTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let uncertainProvider = MockUncertainProvider()
        uncertainProvider.simulatedHealth = .degraded("Simulated missing helper")

        let restrictionEngine = RestrictionEngine(
            browserController: BrowserController(),
            appRestrictionProvider: nil,
            additionalProviders: [uncertainProvider],
            recoveryStore: RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("rs.json"), integrityService: integrity)
        )

        let snapshot = EnvironmentSnapshot(
            environmentName: "Env",
            allowedApplications: [],
            allowedWebsites: [],
            restrictionPolicy: .browserFocusedStudy,
            browserSettings: BrowserSettings(),
            capabilitiesAtCapture: []
        )

        let result = restrictionEngine.activateRestrictions(for: snapshot, sessionID: UUID())
        if case .failed = result {
            XCTAssertFalse(restrictionEngine.isActive)
        } else {
            XCTFail("Expected activation failure when provider does not verify active health")
        }

        // Healthy activation followed by runtime degradation moves state to .uncertain
        uncertainProvider.simulatedHealth = .active
        _ = restrictionEngine.activateRestrictions(for: snapshot, sessionID: UUID())
        XCTAssertEqual(restrictionEngine.currentState, .active)

        uncertainProvider.simulatedHealth = .degraded("Helper stopped")
        restrictionEngine.reconcileProviderHealth()
        XCTAssertEqual(restrictionEngine.currentState, .uncertain)
        XCTAssertEqual(restrictionEngine.statusSummary.tone, .uncertain)
    }

    @MainActor
    func testWatchdogInstallArmDisarmLoopBreakerAndUninstall() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockWatchdogTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let launchAgentsDir = tempDir.appendingPathComponent("LaunchAgents", isDirectory: true)
        let supportDir = tempDir.appendingPathComponent("Support", isDirectory: true)
        let launchctl = MockLaunchctlController()
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000))
        let integrity = SessionIntegrityService(keychain: InMemoryKeychainStore())
        let auditLog = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: tempDir.appendingPathComponent("audit.json"))

        let watchdog = WatchdogService(
            launchAgentDirectoryURL: launchAgentsDir,
            supportDirectoryURL: supportDir,
            appBundlePathProvider: { "/Applications/StudyLock.app" },
            launchctl: launchctl,
            clock: clock,
            auditLog: auditLog,
            initiallyEnabled: false
        )

        XCTAssertFalse(watchdog.isEnabled)
        XCTAssertFalse(watchdog.isPlistInstalled)

        // Enable installs transparent PathState plist and bootstraps launchctl
        try watchdog.setEnabled(true)
        XCTAssertTrue(watchdog.isEnabled)
        XCTAssertTrue(watchdog.isPlistInstalled)
        XCTAssertEqual(launchctl.bootstrappedURLs.count, 1)

        // Arming writes armed flag; disarming on intentional exit removes flag
        watchdog.armForActiveSession()
        XCTAssertTrue(watchdog.isArmed)
        watchdog.disarm(reason: "Intentional exit")
        XCTAssertFalse(watchdog.isArmed)

        // Rapid relaunch loop breaker disarms flag on 3rd launch inside 90s window
        watchdog.armForActiveSession()
        XCTAssertFalse(watchdog.recordLaunchAndCheckLoopBreaker(hasPersistedLock: false))
        clock.advance(seconds: 10)
        XCTAssertFalse(watchdog.recordLaunchAndCheckLoopBreaker(hasPersistedLock: false))
        clock.advance(seconds: 10)
        XCTAssertTrue(watchdog.recordLaunchAndCheckLoopBreaker(hasPersistedLock: false))
        XCTAssertTrue(watchdog.didTripLoopBreaker)
        XCTAssertFalse(watchdog.isArmed)

        // Disable / uninstall removes plist cleanly
        try watchdog.setEnabled(false)
        XCTAssertFalse(watchdog.isEnabled)
        XCTAssertFalse(watchdog.isPlistInstalled)
        XCTAssertGreaterThanOrEqual(launchctl.bootedOutLabels.count, 1)
    }

    @MainActor
    func testForceQuitProtectionArmsSessionOnlyWhenOptInIsDisabled() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockWatchdogSessionOnlyTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let launchAgentsDir = tempDir.appendingPathComponent("LaunchAgents", isDirectory: true)
        let supportDir = tempDir.appendingPathComponent("Support", isDirectory: true)
        let launchctl = MockLaunchctlController()
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000))
        let integrity = SessionIntegrityService(keychain: InMemoryKeychainStore())
        let auditLog = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: tempDir.appendingPathComponent("audit.json"))

        let watchdog = WatchdogService(
            launchAgentDirectoryURL: launchAgentsDir,
            supportDirectoryURL: supportDir,
            appBundlePathProvider: { "/Applications/StudyLock.app" },
            launchctl: launchctl,
            clock: clock,
            auditLog: auditLog,
            initiallyEnabled: false
        )

        // Starting a locked session must protect against Force Quit (SIGKILL) even when the
        // user never opted into a permanently installed LaunchAgent.
        watchdog.armForActiveSession()
        XCTAssertFalse(watchdog.isEnabled)
        XCTAssertTrue(watchdog.isArmed)
        XCTAssertTrue(watchdog.isPlistInstalled)
        XCTAssertEqual(launchctl.bootstrappedURLs.count, 1)

        // The agent is a single long-lived watcher, not a short-lived "open" command that
        // KeepAlive would restart every throttle interval while the flag exists.
        let plist = watchdog.buildLaunchAgentPlistDictionary()
        let arguments = try XCTUnwrap(plist["ProgramArguments"] as? [String])
        XCTAssertEqual(arguments.first, "/bin/sh")
        XCTAssertTrue(arguments.contains { $0.contains("pgrep -x StudyLock") })
        XCTAssertTrue(arguments.contains { $0.contains("/usr/bin/open -b") })

        // Disabling protection mid-lock would itself be a bypass.
        XCTAssertThrowsError(try watchdog.setEnabled(false)) { error in
            XCTAssertEqual(error as? WatchdogError, .cannotDisableWhileArmed)
        }

        // Ending the session removes the transient background item again.
        watchdog.disarm(reason: "Session completed")
        XCTAssertFalse(watchdog.isArmed)
        XCTAssertFalse(watchdog.isPlistInstalled)
        XCTAssertGreaterThanOrEqual(launchctl.bootedOutLabels.count, 1)
    }

    @MainActor
    func testLoopBreakerKeepsProtectionArmedWhenLockIsPersisted() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockWatchdogPersistedLockTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let launchAgentsDir = tempDir.appendingPathComponent("LaunchAgents", isDirectory: true)
        let supportDir = tempDir.appendingPathComponent("Support", isDirectory: true)
        let launchctl = MockLaunchctlController()
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000))
        let integrity = SessionIntegrityService(keychain: InMemoryKeychainStore())
        let auditLog = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: tempDir.appendingPathComponent("audit.json"))

        let watchdog = WatchdogService(
            launchAgentDirectoryURL: launchAgentsDir,
            supportDirectoryURL: supportDir,
            appBundlePathProvider: { "/Applications/StudyLock.app" },
            launchctl: launchctl,
            clock: clock,
            auditLog: auditLog,
            initiallyEnabled: false
        )

        watchdog.armForActiveSession()
        for _ in 0..<WatchdogService.maxRelaunchesWithPersistedLock {
            _ = watchdog.recordLaunchAndCheckLoopBreaker(hasPersistedLock: true)
        }

        XCTAssertTrue(watchdog.didTripLoopBreaker)
        XCTAssertTrue(watchdog.isArmed, "A persisted lock must never be disarmed by repeat force quits.")
        XCTAssertTrue(watchdog.isPlistInstalled)
    }
}
