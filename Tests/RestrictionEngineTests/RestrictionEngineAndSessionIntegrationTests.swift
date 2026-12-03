import AppKit
import SwiftData
import XCTest
@testable import StudyLock

@MainActor
private final class MockWorkspaceController: WorkspaceControlling {
    var selfBundleIdentifier: String? = "com.studylock.app"
    var isSelfActive: Bool = true
    var currentPresentationOptions: NSApplication.PresentationOptions = []

    var runningApps: [WorkspaceApplicationSnapshot] = []
    var terminatedPIDs: [(pid: Int32, force: Bool)] = []
    var hiddenPIDs: [Int32] = []
    var activateSelfCallCount = 0
    var isObserving = false
    var observerRegistrationCount = 0
    var stopObservingCallCount = 0
    var shouldThrowOnPresentationOptions = false
    var shouldIgnorePresentationOptionsClear = false
    var shouldRetainObserverAfterStop = false
    var shouldThrowAfterApplyingPresentationOptions = false
    private(set) var presentationOptionsWrites: [NSApplication.PresentationOptions] = []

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
        terminatedPIDs.append((pid, force))
        return true
    }

    func activateSelf() {
        activateSelfCallCount += 1
    }

    func setPresentationOptions(_ options: NSApplication.PresentationOptions) throws {
        presentationOptionsWrites.append(options)
        if shouldThrowOnPresentationOptions {
            throw RestrictionEngineError.deactivationFailed("Simulated presentation options error")
        }
        if options.isEmpty && shouldIgnorePresentationOptionsClear {
            return
        }
        currentPresentationOptions = options
        if shouldThrowAfterApplyingPresentationOptions {
            throw RestrictionEngineError.deactivationFailed("Simulated post-application presentation error")
        }
    }

    func startObserving(
        onLaunch: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void,
        onActivate: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void
    ) {
        isObserving = true
        observerRegistrationCount += 1
        self.onLaunch = onLaunch
        self.onActivate = onActivate
    }

    func stopObserving() {
        stopObservingCallCount += 1
        if !shouldRetainObserverAfterStop {
            isObserving = false
            onLaunch = nil
            onActivate = nil
        }
    }

    func simulateLaunch(_ app: WorkspaceApplicationSnapshot) {
        onLaunch?(app)
    }

    func simulateActivate(_ app: WorkspaceApplicationSnapshot) {
        onActivate?(app)
    }
}

@MainActor
private final class FailingMockProvider: RestrictionProvider {
    let providerID = "mock_failing_provider"
    var isActive: Bool = false
    var shouldFailActivate = false
    var shouldFailDeactivate = false
    var shouldRemainActiveAfterDeactivate = false

    func isApplicable(for policy: RestrictionPolicy) -> Bool { true }

    func activate(using snapshot: EnvironmentSnapshot) throws -> ProviderActivationResult {
        if shouldFailActivate {
            throw RestrictionEngineError.activationFailed("Simulated provider failure")
        }
        isActive = true
        return ProviderActivationResult(providerID: providerID, isActive: true, detail: "Mock active")
    }

    func deactivate() throws {
        if shouldFailDeactivate {
            throw RestrictionEngineError.deactivationFailed("Simulated cleanup failure")
        }
        if !shouldRemainActiveAfterDeactivate {
            isActive = false
        }
    }

    func healthStatus() -> ProviderHealthStatus {
        isActive ? .active : .inactive
    }
}

@MainActor
private final class LateResidualMockProvider: RestrictionProvider {
    let providerID = "mock_late_residual_provider"
    private var isEnforcing = false
    private var isAfterCleanup = false
    private var residualReadCount = 0
    var shouldReportLateResidual = true

    var isActive: Bool {
        guard isAfterCleanup, shouldReportLateResidual else { return isEnforcing }
        residualReadCount += 1
        return residualReadCount >= 2
    }

    func isApplicable(for policy: RestrictionPolicy) -> Bool { true }

    func activate(using snapshot: EnvironmentSnapshot) throws -> ProviderActivationResult {
        isEnforcing = true
        isAfterCleanup = false
        return ProviderActivationResult(providerID: providerID, isActive: true, detail: "Mock active")
    }

    func deactivate() throws {
        isEnforcing = false
        isAfterCleanup = true
        residualReadCount = 0
    }

    func healthStatus() -> ProviderHealthStatus {
        isEnforcing ? .active : .inactive
    }
}

final class RestrictionEngineAndSessionIntegrationTests: XCTestCase {
    @MainActor
    private func makeStack(
        tempDir: URL,
        authorized: Bool = true,
        extraProvider: (any RestrictionProvider)? = nil
    ) throws -> (
        container: ModelContainer,
        workspace: MockWorkspaceController,
        authManager: RestrictionAuthorizationManager,
        browserController: BrowserController,
        restrictionEngine: RestrictionEngine,
        sessionEngine: SessionEngine,
        clock: MockClockSource
    ) {
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let workspace = MockWorkspaceController()
        let probe = RuntimeEnvironmentProbe(isSandboxed: false, isWebKitAvailable: true, osVersionString: "macOS 26")
        let authManager = RestrictionAuthorizationManager(
            store: FileAuthorizationStore(fileURL: tempDir.appendingPathComponent("auth.json")),
            probe: probe
        )
        if authorized {
            authManager.grantAppGuardAuthorization()
        }
        let browserController = BrowserController()
        let appProvider = MacOSAppRestrictionProvider(workspace: workspace)
        let restrictionEngine = RestrictionEngine(
            authorizationManager: authManager,
            browserController: browserController,
            appRestrictionProvider: appProvider,
            additionalProviders: extraProvider.map { [$0] } ?? [],
            recoveryStore: RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json")),
            probe: probe
        )
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000), continuousUptimeSeconds: 1_000, bootSessionID: "BOOT-1")
        let sessionEngine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: ActiveSessionSnapshotStore(fileURL: tempDir.appendingPathComponent("active_session.json")),
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine
        )
        return (container, workspace, authManager, browserController, restrictionEngine, sessionEngine, clock)
    }

    @MainActor
    func testAppGuardProtectsSystemSafeListAllowsApprovedAndTerminatesExternalBrowsers() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockAppGuardTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        stack.workspace.runningApps = [
            WorkspaceApplicationSnapshot(pid: 1, bundleIdentifier: "com.apple.finder", localizedName: "Finder", isRegularActivationPolicy: true, isTerminated: false, isCurrentApplication: false),
            WorkspaceApplicationSnapshot(pid: 2, bundleIdentifier: "com.apple.dock", localizedName: "Dock", isRegularActivationPolicy: true, isTerminated: false, isCurrentApplication: false),
            WorkspaceApplicationSnapshot(pid: 3, bundleIdentifier: "com.microsoft.VSCode", localizedName: "Visual Studio Code", isRegularActivationPolicy: true, isTerminated: false, isCurrentApplication: false),
            WorkspaceApplicationSnapshot(pid: 4, bundleIdentifier: "com.apple.Safari", localizedName: "Safari", isRegularActivationPolicy: true, isTerminated: false, isCurrentApplication: false),
            WorkspaceApplicationSnapshot(pid: 5, bundleIdentifier: "com.example.daemon", localizedName: "AudioHelper", isRegularActivationPolicy: false, isTerminated: false, isCurrentApplication: false)
        ]

        let draft = SessionConfigurationDraft(
            name: "Strict Coding",
            durationMinutes: 30,
            strictness: .strictSingleApp,
            allowedApplications: [AllowedApplicationEntry(bundleIdentifier: "com.microsoft.VSCode", displayName: "Visual Studio Code")],
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            restrictionPolicy: .strictStudy
        )
        _ = try stack.sessionEngine.startSession(from: draft)

        XCTAssertTrue(stack.workspace.isObserving)
        XCTAssertEqual(stack.workspace.terminatedPIDs.map(\.pid), [4])
        XCTAssertTrue(stack.workspace.currentPresentationOptions.contains(.hideDock))
        XCTAssertTrue(stack.workspace.currentPresentationOptions.contains(.disableProcessSwitching))

        // Launching Comet mid-session is blocked
        stack.workspace.simulateLaunch(
            WorkspaceApplicationSnapshot(pid: 99, bundleIdentifier: "ai.perplexity.comet", localizedName: "Comet", isRegularActivationPolicy: true, isTerminated: false, isCurrentApplication: false)
        )
        XCTAssertEqual(stack.workspace.terminatedPIDs.map(\.pid), [4, 99])

        // Resigning active clears foreground PresentationOptions; becoming active restores them
        stack.workspace.isSelfActive = false
        stack.sessionEngine.handleAppWillResignActive()
        XCTAssertTrue(stack.workspace.currentPresentationOptions.isEmpty)

        stack.workspace.isSelfActive = true
        stack.sessionEngine.handleAppDidBecomeActive()
        XCTAssertTrue(stack.workspace.currentPresentationOptions.contains(.hideDock))

        // Completing session idempotently deactivates restrictions & restores environment
        _ = try stack.sessionEngine.completeActiveSession(reason: .completedNormally)
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertTrue(stack.workspace.currentPresentationOptions.isEmpty)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)

        // Calling deactivate a second time is safe and idempotent
        try stack.restrictionEngine.deactivateRestrictions(reason: .sessionCompleted)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
    }

    @MainActor
    func testAuthorizationRequiredDenialRollbackAndRevocation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockAuthFlowTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: false)
        let draft = SessionConfigurationDraft(
            name: "Needs Auth",
            durationMinutes: 25,
            restrictionPolicy: .balancedStudy
        )

        XCTAssertThrowsError(try stack.sessionEngine.startSession(from: draft)) { error in
            guard case SessionEngineError.restrictionAuthorizationRequired = error else {
                return XCTFail("Expected restrictionAuthorizationRequired, got \(error)")
            }
        }
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertTrue(stack.authManager.isPresentingAuthorizationPrompt)

        // Browser-focused policy works without App Guard authorization
        let browserOnlyDraft = SessionConfigurationDraft(
            name: "Browser Focused",
            durationMinutes: 25,
            allowedWebsites: [AllowedWebsiteEntry(domain: "developer.mozilla.org")],
            restrictionPolicy: .browserFocusedStudy
        )
        _ = try stack.sessionEngine.startSession(from: browserOnlyDraft)
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.restrictionEngine.statusSummary.tone, .browserOnly)

        // Cancel session deactivates cleanly
        _ = try stack.sessionEngine.cancelActiveSession()
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)

        // Authorize, start with App Guard, then revoke mid-session
        stack.authManager.grantAppGuardAuthorization()
        _ = try stack.sessionEngine.startSession(from: draft)
        XCTAssertTrue(stack.restrictionEngine.appRestrictionProvider?.isActive ?? false)

        stack.authManager.revokeAppGuardAuthorization()
        XCTAssertFalse(stack.restrictionEngine.appRestrictionProvider?.isActive ?? true)
        XCTAssertNotNil(stack.restrictionEngine.recoveryNotice)
    }

    @MainActor
    func testProviderFailureRollsBackSessionAndDeactivationFailureEntersRecovery() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockFailureTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let failingProvider = FailingMockProvider()
        failingProvider.shouldFailActivate = true
        let stack = try makeStack(tempDir: tempDir, authorized: true, extraProvider: failingProvider)

        let draft = SessionConfigurationDraft(
            name: "Provider Failure",
            durationMinutes: 25,
            restrictionPolicy: .balancedStudy
        )

        XCTAssertThrowsError(try stack.sessionEngine.startSession(from: draft)) { error in
            guard case SessionEngineError.restrictionActivationFailed = error else {
                return XCTFail("Expected restrictionActivationFailed, got \(error)")
            }
        }
        // Earlier providers (browser & app guard) rolled back cleanly
        XCTAssertFalse(stack.restrictionEngine.browserProvider.isActive)
        XCTAssertFalse(stack.restrictionEngine.appRestrictionProvider?.isActive ?? true)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)

        // Start succeeds when provider works, then simulate cleanup failure on completion
        failingProvider.shouldFailActivate = false
        _ = try stack.sessionEngine.startSession(from: draft)
        XCTAssertTrue(failingProvider.isActive)

        failingProvider.shouldFailDeactivate = true
        XCTAssertThrowsError(try stack.sessionEngine.completeActiveSession(reason: .completedNormally)) { error in
            guard case SessionEngineError.restrictionDeactivationFailed = error else {
                return XCTFail("Expected restrictionDeactivationFailed, got \(error)")
            }
        }
        // Session must NOT report cleanly unlocked while deactivation failed
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.restrictionEngine.currentState, .deactivationFailed)
        XCTAssertNotEqual(stack.sessionEngine.currentState, .unlocked)

        // Retry cleanup once provider recovers -> finishes pending unlock honestly
        failingProvider.shouldFailDeactivate = false
        try stack.sessionEngine.retryPendingRestrictionCleanup()
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
    }

    @MainActor
    func testRetryCleanupDetectsAndRemovesStaleWorkspaceObserverBeforeUnlocking() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockResidualObserver-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        let recoveryStore = RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        let draft = SessionConfigurationDraft(
            name: "Observer Cleanup",
            durationMinutes: 25,
            restrictionPolicy: .strictStudy
        )
        let record = try stack.sessionEngine.startSession(from: draft)
        stack.workspace.shouldRetainObserverAfterStop = true

        XCTAssertThrowsError(try stack.sessionEngine.completeActiveSession(reason: .completedNormally))
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertNotEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertTrue(stack.sessionEngine.recoveryNotice?.contains("NSWorkspace launch/activation observers") ?? false)
        XCTAssertTrue(stack.workspace.isObserving)
        XCTAssertFalse(
            stack.sessionEngine.recoveryNotice?.contains("NSApplication presentation options") ?? true,
            "Observer cleanup failure must not be reported as a presentation-options failure."
        )
        if case let .loaded(record) = recoveryStore.load() {
            XCTAssertEqual(record.state, .deactivating)
        } else {
            XCTFail("Restriction recovery state must be retained until enforcement cleanup succeeds.")
        }

        let terminationCount = stack.workspace.terminatedPIDs.count
        stack.workspace.simulateLaunch(
            WorkspaceApplicationSnapshot(
                pid: 9001,
                bundleIdentifier: "com.brave.Browser",
                localizedName: "Brave Browser",
                isRegularActivationPolicy: true,
                isTerminated: false,
                isCurrentApplication: false
            )
        )
        XCTAssertEqual(stack.workspace.terminatedPIDs.count, terminationCount)

        stack.workspace.shouldRetainObserverAfterStop = false
        try stack.sessionEngine.retryPendingRestrictionCleanup()
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertEqual(stack.sessionEngine.lastCompletedSession?.sessionID, record.sessionID)
        XCTAssertEqual(recoveryStore.load(), .none)

        try stack.restrictionEngine.deactivateRestrictions(reason: .recoveryCleanup)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
    }

    @MainActor
    func testPresentationOptionsReadbackMustBeEmptyBeforeSessionUnlocks() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockResidualPresentation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        let recoveryStore = RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        let draft = SessionConfigurationDraft(
            name: "Presentation Cleanup",
            durationMinutes: 25,
            restrictionPolicy: .strictStudy
        )
        _ = try stack.sessionEngine.startSession(from: draft)
        stack.workspace.shouldIgnorePresentationOptionsClear = true

        XCTAssertThrowsError(try stack.sessionEngine.completeActiveSession(reason: .completedNormally))
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertNotEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertTrue(stack.sessionEngine.recoveryNotice?.contains("NSApplication presentation options") ?? false)
        XCTAssertFalse(
            stack.sessionEngine.recoveryNotice?.contains("NSWorkspace launch/activation observers") ?? true,
            "Presentation cleanup failure must not be reported as an observer failure."
        )
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertFalse(stack.workspace.currentPresentationOptions.isEmpty)
        if case let .loaded(record) = recoveryStore.load() {
            XCTAssertEqual(record.state, .deactivating)
        } else {
            XCTFail("Recovery state must remain persisted while presentation options are active.")
        }

        stack.workspace.shouldIgnorePresentationOptionsClear = false
        try stack.sessionEngine.retryPendingRestrictionCleanup()
        XCTAssertTrue(stack.workspace.currentPresentationOptions.isEmpty)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertEqual(recoveryStore.load(), .none)
    }

    @MainActor
    func testAppGuardRestoresOriginalPresentationOptionsWithoutRemovingExistingFlags() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockPresentationRestore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        let original: NSApplication.PresentationOptions = [.autoHideMenuBar, .hideDock]
        stack.workspace.currentPresentationOptions = original

        _ = try stack.sessionEngine.startSession(
            from: SessionConfigurationDraft(
                name: "Restore Presentation Options",
                durationMinutes: 25,
                restrictionPolicy: .strictStudy
            )
        )
        XCTAssertTrue(stack.workspace.currentPresentationOptions.contains(.disableProcessSwitching))
        XCTAssertTrue(stack.workspace.currentPresentationOptions.contains(.disableForceQuit))

        try stack.sessionEngine.completeActiveSession(reason: .completedNormally)
        XCTAssertEqual(stack.workspace.currentPresentationOptions, original)
        XCTAssertEqual(stack.workspace.presentationOptionsWrites.last, original)
    }

    @MainActor
    func testPresentationOptionsReadbackOverridesSetterErrorWhenRestoreSucceeded() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockPresentationReadback-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        let original: NSApplication.PresentationOptions = [.autoHideMenuBar]
        stack.workspace.currentPresentationOptions = original
        _ = try stack.sessionEngine.startSession(
            from: SessionConfigurationDraft(
                name: "Presentation Readback",
                durationMinutes: 25,
                restrictionPolicy: .strictStudy
            )
        )
        stack.workspace.shouldThrowAfterApplyingPresentationOptions = true

        XCTAssertNoThrow(try stack.sessionEngine.completeActiveSession(reason: .completedNormally))
        XCTAssertEqual(stack.workspace.currentPresentationOptions, original)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
    }

    @MainActor
    func testRecoveryStoreIsPreservedForResidualProviderUntilRetrySucceeds() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockGlobalCleanupVerification-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let residualProvider = FailingMockProvider()
        let stack = try makeStack(
            tempDir: tempDir,
            authorized: true,
            extraProvider: residualProvider
        )
        let recoveryStore = RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        _ = try stack.sessionEngine.startSession(
            from: SessionConfigurationDraft(
                name: "Global Cleanup Verification",
                durationMinutes: 25,
                restrictionPolicy: .strictStudy
            )
        )
        residualProvider.shouldRemainActiveAfterDeactivate = true

        XCTAssertThrowsError(try stack.sessionEngine.completeActiveSession(reason: .completedNormally))
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        XCTAssertTrue(stack.sessionEngine.recoveryNotice?.contains("mock_failing_provider") ?? false)
        if case let .loaded(record) = recoveryStore.load() {
            XCTAssertEqual(record.state, .deactivating)
        } else {
            XCTFail("Recovery record was cleared despite residual provider enforcement.")
        }

        residualProvider.shouldRemainActiveAfterDeactivate = false
        try stack.sessionEngine.retryPendingRestrictionCleanup()
        XCTAssertEqual(recoveryStore.load(), .none)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
    }

    @MainActor
    func testRecoveryRecordSurvivesFinalGlobalResidualCheckAndRetry() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockLateResidual-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let residualProvider = LateResidualMockProvider()
        let stack = try makeStack(
            tempDir: tempDir,
            authorized: true,
            extraProvider: residualProvider
        )
        let recoveryStore = RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        _ = try stack.sessionEngine.startSession(
            from: SessionConfigurationDraft(
                name: "Final Residual Check",
                durationMinutes: 25,
                restrictionPolicy: .strictStudy
            )
        )

        XCTAssertThrowsError(try stack.sessionEngine.completeActiveSession(reason: .completedNormally))
        XCTAssertTrue(stack.sessionEngine.recoveryNotice?.contains("Global restriction verification failed") ?? false)
        XCTAssertTrue(stack.sessionEngine.hasActiveSession)
        if case let .loaded(record) = recoveryStore.load() {
            XCTAssertEqual(record.state, .deactivating)
        } else {
            XCTFail("Recovery state must remain persisted when the final global check detects enforcement.")
        }

        residualProvider.shouldReportLateResidual = false
        try stack.sessionEngine.retryPendingRestrictionCleanup()
        XCTAssertEqual(recoveryStore.load(), .none)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
    }

    @MainActor
    func testConcurrentSessionCleanupRequestsCompleteOnlyOnce() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockConcurrentCleanup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        _ = try stack.sessionEngine.startSession(
            from: SessionConfigurationDraft(
                name: "Concurrent Cleanup",
                durationMinutes: 25,
                restrictionPolicy: .strictStudy
            )
        )

        async let first: Bool = MainActor.run {
            try stack.sessionEngine.completeActiveSession(reason: .completedNormally) != nil
        }
        async let second: Bool = MainActor.run {
            try stack.sessionEngine.completeActiveSession(reason: .completedNormally) != nil
        }
        let results = try await (first, second)

        XCTAssertEqual([results.0, results.1].filter { $0 }.count, 1)
        XCTAssertFalse(stack.sessionEngine.hasActiveSession)
        XCTAssertEqual(stack.sessionEngine.currentState, .unlocked)
        XCTAssertFalse(stack.workspace.isObserving)
        XCTAssertTrue(stack.workspace.currentPresentationOptions.isEmpty)
    }

    @MainActor
    func testStaleRestrictionStateCleanedUpOnLaunchWhenSessionExpiredOrAbsent() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockStaleRestrictionTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let recoveryStore = RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        try recoveryStore.save(
            PersistedRestrictionState(
                sessionID: UUID(),
                environmentSnapshotID: UUID(),
                state: .active,
                activeProviderIDs: ["study_browser_allowlist", "macos_nsworkspace_app_guard"],
                policy: .balancedStudy
            )
        )

        let stack = try makeStack(tempDir: tempDir, authorized: true)
        let outcome = stack.sessionEngine.recoverOnLaunch()
        XCTAssertEqual(outcome, .none)
        XCTAssertEqual(stack.restrictionEngine.currentState, .inactive)
        XCTAssertEqual(recoveryStore.load(), .none)
        XCTAssertNotNil(stack.restrictionEngine.recoveryNotice)
    }

    @MainActor
    func testRealMacOSLiveWorkspaceSafeListInspection() {
        let liveWorkspace = LiveWorkspaceController()
        let running = liveWorkspace.runningApplications()
        XCTAssertFalse(running.isEmpty)

        let dummySnapshot = EnvironmentSnapshot(
            environmentName: "Live Safe-List Check",
            allowedApplications: [],
            allowedWebsites: [],
            restrictionPolicy: .strictStudy,
            browserSettings: BrowserSettings(),
            capabilitiesAtCapture: []
        )

        for app in running {
            if let bundleID = app.bundleIdentifier?.lowercased(),
               MacOSAppGuardPolicy.protectedSystemBundleIdentifiers.contains(bundleID) {
                let eval = MacOSAppGuardPolicy.evaluate(
                    application: app,
                    snapshot: dummySnapshot,
                    selfBundleIdentifier: liveWorkspace.selfBundleIdentifier
                )
                XCTAssertEqual(eval, .protectedSystemProcess)
            }
        }
    }
}
