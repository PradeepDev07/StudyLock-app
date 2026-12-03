import AppKit
import SwiftData
import XCTest
@testable import StudyLock

@MainActor
private final class UnlockTestWorkspaceController: WorkspaceControlling {
    var selfBundleIdentifier: String? = "com.studylock.app"
    var isSelfActive: Bool = true
    var isObserving: Bool = false
    var currentPresentationOptions: NSApplication.PresentationOptions = []

    var runningApps: [WorkspaceApplicationSnapshot] = []
    var terminatedApps: [(pid: Int32, bundleID: String, force: Bool)] = []
    var hiddenPIDs: [Int32] = []
    var startObservingCount = 0
    var stopObservingCount = 0
    var shouldThrowOnPresentationOptions = false

    private var onLaunch: (@MainActor (WorkspaceApplicationSnapshot) -> Void)?
    private var onActivate: (@MainActor (WorkspaceApplicationSnapshot) -> Void)?

    func runningApplications() -> [WorkspaceApplicationSnapshot] {
        runningApps
    }

    func hideApplication(pid: Int32) -> Bool {
        hiddenPIDs.append(pid)
        return true
    }

    func terminateApplication(pid: Int32, force: Bool) -> Bool {
        let bundleID = runningApps.first(where: { $0.pid == pid })?.bundleIdentifier ?? "launched.\(pid)"
        terminatedApps.append((pid: pid, bundleID: bundleID, force: force))
        return true
    }

    func activateSelf() {}

    func setPresentationOptions(_ options: NSApplication.PresentationOptions) throws {
        if shouldThrowOnPresentationOptions {
            throw RestrictionEngineError.deactivationFailed("Simulated presentation option failure")
        }
        currentPresentationOptions = options
    }

    func startObserving(
        onLaunch: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void,
        onActivate: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void
    ) {
        isObserving = true
        startObservingCount += 1
        self.onLaunch = onLaunch
        self.onActivate = onActivate
    }

    func stopObserving() {
        isObserving = false
        stopObservingCount += 1
        onLaunch = nil
        onActivate = nil
    }

    func captureLaunchHandler() -> (@MainActor (WorkspaceApplicationSnapshot) -> Void)? {
        onLaunch
    }

    func simulateLaunch(_ app: WorkspaceApplicationSnapshot) {
        runningApps.removeAll { $0.pid == app.pid }
        runningApps.append(app)
        onLaunch?(app)
    }

    func simulateActivate(_ app: WorkspaceApplicationSnapshot) {
        runningApps.removeAll { $0.pid == app.pid }
        runningApps.append(app)
        onActivate?(app)
    }
}

final class GuardianUnlockDeactivationTests: XCTestCase {
    @MainActor
    private func makeStack(tempDir: URL) throws -> (
        container: ModelContainer,
        workspace: UnlockTestWorkspaceController,
        guardian: GuardianAuthorizationService,
        watchdog: WatchdogService,
        restrictionEngine: RestrictionEngine,
        sessionEngine: SessionEngine,
        coordinator: AppCoordinator,
        snapshotStore: ActiveSessionSnapshotStore,
        recoveryStore: RestrictionRecoveryStore,
        clock: MockClockSource
    ) {
        let container = try PersistenceContainer.makeContainer(inMemory: false, storeURL: tempDir.appendingPathComponent("StudyLock.store"))
        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000), continuousUptimeSeconds: 1_000, bootSessionID: "BOOT-1")
        let auditLog = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: tempDir.appendingPathComponent("audit.json"))
        let rateLimiter = AuthorizationRateLimiter(clock: clock, integrityService: integrity, fileURL: tempDir.appendingPathComponent("rl.json"))
        let guardian = GuardianAuthorizationService(
            keychain: keychain,
            rateLimiter: rateLimiter,
            auditLog: auditLog,
            integrityService: integrity,
            iterations: 10_000
        )
        let recoveryKey = try guardian.beginSetup(password: "GuardianUnlock!23", confirmPassword: "GuardianUnlock!23")
        guardian.confirmRecoveryKeySaved()
        try guardian.completeSetupVerification(enteredRecoveryKey: recoveryKey)

        let workspace = UnlockTestWorkspaceController()
        let probe = RuntimeEnvironmentProbe(isSandboxed: false, isWebKitAvailable: true, osVersionString: "macOS 26.6")
        let authManager = RestrictionAuthorizationManager(
            store: FileAuthorizationStore(fileURL: tempDir.appendingPathComponent("auth.json")),
            probe: probe
        )
        authManager.grantAppGuardAuthorization()

        let browserController = BrowserController()
        let appProvider = MacOSAppRestrictionProvider(workspace: workspace)
        let recoveryStore = RestrictionRecoveryStore(
            fileURL: tempDir.appendingPathComponent("restriction_state.json"),
            integrityService: integrity
        )
        let restrictionEngine = RestrictionEngine(
            authorizationManager: authManager,
            browserController: browserController,
            appRestrictionProvider: appProvider,
            recoveryStore: recoveryStore,
            probe: probe,
            auditLog: auditLog
        )

        let launchctl = MockLaunchctlController()
        let watchdog = WatchdogService(
            launchAgentDirectoryURL: tempDir.appendingPathComponent("LaunchAgents", isDirectory: true),
            supportDirectoryURL: tempDir.appendingPathComponent("Support", isDirectory: true),
            appBundlePathProvider: { "/Applications/StudyLock.app" },
            launchctl: launchctl,
            clock: clock,
            auditLog: auditLog
        )
        try watchdog.setEnabled(true)

        let snapshotStore = ActiveSessionSnapshotStore(
            fileURL: tempDir.appendingPathComponent("active_session.json"),
            integrityService: integrity
        )
        let sessionEngine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine,
            integrityService: integrity,
            guardianService: guardian,
            auditLog: auditLog,
            watchdogService: watchdog
        )
        let coordinator = AppCoordinator(
            sessionEngine: sessionEngine,
            restrictionEngine: restrictionEngine,
            browserController: browserController,
            guardianService: guardian,
            integrityService: integrity,
            auditLog: auditLog,
            watchdogService: watchdog
        )

        return (container, workspace, guardian, watchdog, restrictionEngine, sessionEngine, coordinator, snapshotStore, recoveryStore, clock)
    }

    @MainActor
    func testGuardianUnlockDeactivatesAppGuardStopsObserversDisarmsWatchdogAndAllowsBraveLaunch() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockGuardianUnlockTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir)

        let braveApp = WorkspaceApplicationSnapshot(
            pid: 4001,
            bundleIdentifier: "com.brave.Browser",
            localizedName: "Brave Browser",
            isRegularActivationPolicy: true,
            isTerminated: false,
            isCurrentApplication: false
        )
        let blockedDistraction = WorkspaceApplicationSnapshot(
            pid: 4002,
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            localizedName: "Slack",
            isRegularActivationPolicy: true,
            isTerminated: false,
            isCurrentApplication: false
        )
        let allowedXcode = WorkspaceApplicationSnapshot(
            pid: 4003,
            bundleIdentifier: "com.apple.dt.Xcode",
            localizedName: "Xcode",
            isRegularActivationPolicy: true,
            isTerminated: false,
            isCurrentApplication: false
        )
        stack.workspace.runningApps = [allowedXcode]

        let draft = SessionConfigurationDraft(
            name: "Strict Guardian Study",
            durationMinutes: 45,
            strictness: .strictSingleApp,
            allowedApplications: [AllowedApplicationEntry(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode")],
            allowedWebsites: [AllowedWebsiteEntry(domain: "developer.apple.com")],
            restrictionPolicy: .strictStudy
        )

        let record = try stack.sessionEngine.startSession(from: draft)
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertTrue(stack.workspace.isObserving)
        XCTAssertTrue(stack.restrictionEngine.appRestrictionProvider?.isActive ?? false)
        XCTAssertTrue(stack.watchdog.status.isArmed)
        XCTAssertFalse(stack.workspace.currentPresentationOptions.isEmpty)

        // During active session, launching Brave & Slack is blocked immediately
        stack.workspace.simulateLaunch(braveApp)
        stack.workspace.simulateActivate(blockedDistraction)
        XCTAssertEqual(stack.workspace.terminatedApps.count, 2)
        XCTAssertTrue(stack.workspace.terminatedApps.contains(where: { $0.pid == braveApp.pid }))
        XCTAssertTrue(stack.workspace.terminatedApps.contains(where: { $0.pid == blockedDistraction.pid }))

        // Capture a pre-unlock launch closure to prove stale callbacks drop cleanly after unlock
        let staleClosureBeforeUnlock = try XCTUnwrap(stack.workspace.captureLaunchHandler())

        // Wrong Guardian password fails authorization without unlocking
        XCTAssertThrowsError(
            try stack.guardian.verifyForProtectedAction(.endSessionEarly, password: "WrongPassword!", sessionID: record.sessionID)
        )
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertTrue(stack.workspace.isObserving)

        // Correct Guardian password unlocks cleanly
        var observedCompletedSession: StudySessionRecord?
        stack.sessionEngine.onSessionCompleted = { completed in
            observedCompletedSession = completed
        }

        let outcome = try stack.guardian.verifyForProtectedAction(
            .endSessionEarly,
            password: "GuardianUnlock!23",
            sessionID: record.sessionID
        )
        XCTAssertTrue(outcome.authorized)

        try stack.sessionEngine.cancelActiveSession(guardianOutcome: outcome)

        XCTAssertNotNil(observedCompletedSession)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
        XCTAssertFalse(stack.restrictionEngine.appRestrictionProvider?.isActive ?? true)
        XCTAssertFalse(stack.restrictionEngine.appRestrictionProvider?.hasResidualEnforcementState ?? true)
        XCTAssertFalse(stack.restrictionEngine.browserProvider.isActive)
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertTrue(stack.workspace.currentPresentationOptions.isEmpty)
        XCTAssertEqual(stack.workspace.stopObservingCount, 1)
        XCTAssertFalse(stack.watchdog.status.isArmed)
        XCTAssertEqual(stack.recoveryStore.load(), .none)

        // Immediately after Guardian unlock: stale closure & new Brave/Slack launches must NOT terminate
        let terminationsBeforeUnlockLaunch = stack.workspace.terminatedApps.count
        let hiddenBeforeUnlockLaunch = stack.workspace.hiddenPIDs.count

        let relaunchedBrave = WorkspaceApplicationSnapshot(
            pid: 5001,
            bundleIdentifier: "com.brave.Browser",
            localizedName: "Brave Browser",
            isRegularActivationPolicy: true,
            isTerminated: false,
            isCurrentApplication: false
        )
        let relaunchedSlack = WorkspaceApplicationSnapshot(
            pid: 5002,
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            localizedName: "Slack",
            isRegularActivationPolicy: true,
            isTerminated: false,
            isCurrentApplication: false
        )

        staleClosureBeforeUnlock(relaunchedBrave)
        stack.workspace.simulateLaunch(relaunchedBrave)
        stack.workspace.simulateActivate(relaunchedBrave)
        stack.workspace.simulateLaunch(relaunchedSlack)

        XCTAssertEqual(stack.workspace.terminatedApps.count, terminationsBeforeUnlockLaunch)
        XCTAssertEqual(stack.workspace.hiddenPIDs.count, hiddenBeforeUnlockLaunch)

        // Even starting a second session later ignores stale closures from session #1 and avoids duplicate observers
        _ = try stack.sessionEngine.startSession(from: draft)
        XCTAssertEqual(stack.workspace.startObservingCount, 2)
        // Starting session #2 sweeps currently running disallowed apps cleanly; stale closures from session #1 add 0 extra terminations
        let terminationsAfterSecondStart = stack.workspace.terminatedApps.count
        XCTAssertGreaterThan(terminationsAfterSecondStart, terminationsBeforeUnlockLaunch)
        staleClosureBeforeUnlock(relaunchedBrave)
        XCTAssertEqual(stack.workspace.terminatedApps.count, terminationsAfterSecondStart)

        // Complete second session via Guardian again cleanly
        let outcome2 = try stack.guardian.verifyForProtectedAction(.endSessionEarly, password: "GuardianUnlock!23", sessionID: stack.sessionEngine.activeSession?.sessionID)
        try stack.sessionEngine.cancelActiveSession(guardianOutcome: outcome2)
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertEqual(stack.workspace.stopObservingCount, 2)
    }

    @MainActor
    func testDeactivationFailureHaltsUnlockHonestlyAndWatchdogDoesNotReactivateUnlockedSession() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockDeactivationFailTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir)
        let draft = SessionConfigurationDraft(
            name: "Strict Failure Test",
            durationMinutes: 30,
            strictness: .strictSingleApp,
            allowedApplications: [],
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            restrictionPolicy: .strictStudy
        )

        let record = try stack.sessionEngine.startSession(from: draft)
        let outcome = try stack.guardian.verifyForProtectedAction(.endSessionEarly, password: "GuardianUnlock!23", sessionID: record.sessionID)

        var completionCallbackCount = 0
        stack.sessionEngine.onSessionCompleted = { _ in
            completionCallbackCount += 1
        }

        // Simulate presentation options failing to reset during unlock
        stack.workspace.shouldThrowOnPresentationOptions = true
        XCTAssertThrowsError(try stack.sessionEngine.cancelActiveSession(guardianOutcome: outcome)) { error in
            guard case SessionEngineError.restrictionDeactivationFailed = error else {
                return XCTFail("Expected restrictionDeactivationFailed, got \(error)")
            }
        }

        // Session must NOT report unlocked while deactivation failed; Watchdog disarmed; observers stopped safely
        XCTAssertEqual(completionCallbackCount, 0)
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertNotEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertEqual(stack.restrictionEngine.currentState, .deactivationFailed)
        XCTAssertTrue(stack.coordinator.canRetryRestrictionCleanup)
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertFalse(stack.watchdog.status.isArmed)

        // Repeated idempotent cleanup once failure clears unlocks cleanly
        stack.workspace.shouldThrowOnPresentationOptions = false
        try stack.sessionEngine.retryPendingRestrictionCleanup()
        XCTAssertEqual(completionCallbackCount, 1)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertTrue(stack.workspace.currentPresentationOptions.isEmpty)

        // Repeated deactivateRestrictions remains idempotent
        try stack.restrictionEngine.deactivateRestrictions(reason: .recoveryCleanup)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)

        // Simulate stale active_session.json left behind after completion -> recoverOnLaunch cleans up & stays unlocked
        let staleSnapshot = ActiveSessionSnapshot(
            sessionID: record.sessionID,
            name: record.name,
            goal: "",
            durationSeconds: record.durationSeconds,
            strictness: record.strictness,
            state: .activeLocked,
            startedAt: stack.clock.now,
            plannedEndAt: stack.clock.now.addingTimeInterval(1800),
            lastPersistedAt: stack.clock.now
        )
        try stack.snapshotStore.save(staleSnapshot)
        stack.watchdog.armForActiveSession()

        let recoveryEngine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: stack.container.mainContext),
            snapshotStore: stack.snapshotStore,
            clock: stack.clock,
            restrictionEngine: stack.restrictionEngine,
            guardianService: stack.guardian,
            watchdogService: stack.watchdog
        )
        let recoveryOutcome = recoveryEngine.recoverOnLaunch()
        XCTAssertEqual(recoveryOutcome, .none)
        XCTAssertFalse(recoveryEngine.hasActiveSession)
        XCTAssertFalse(stack.watchdog.status.isArmed)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
        XCTAssertFalse(stack.workspace.isObserving)
    }
}
