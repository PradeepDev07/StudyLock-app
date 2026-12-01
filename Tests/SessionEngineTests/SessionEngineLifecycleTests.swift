import AppKit
import SwiftData
import XCTest
@testable import StudyLock

final class SessionEngineLifecycleTests: XCTestCase {
    @MainActor
    private struct LifecycleTestFixture {
        let container: ModelContainer
        let context: ModelContext
        let persistence: ConfigurablePersistenceService
        let snapshotStore: ConfigurableSnapshotStore
        let clock: MockClockSource
        let engine: SessionEngine
    }

    private func makeSnapshotURL() -> (tempDir: URL, snapshotURL: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockLifecycleTests-\(UUID().uuidString)", isDirectory: true)
        return (tempDir, tempDir.appendingPathComponent("active_session.json", isDirectory: false))
    }

    @MainActor
    private func makeFixture(
        snapshotURL: URL,
        clock: MockClockSource = MockClockSource(),
        failPersistenceSave: Bool = false,
        failSnapshotSave: Bool = false
    ) throws -> LifecycleTestFixture {
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        let persistence = ConfigurablePersistenceService(modelContext: context)
        persistence.shouldFailSave = failPersistenceSave
        let snapshotStore = ConfigurableSnapshotStore(fileURL: snapshotURL)
        snapshotStore.shouldFailSave = failSnapshotSave
        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )
        return LifecycleTestFixture(
            container: container,
            context: context,
            persistence: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            engine: engine
        )
    }

    @MainActor
    func testStartSessionPersistsRecordAndSnapshotWithExactTimestamps() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 1_000, bootSessionID: "BOOT-A")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let persistence = fixture.persistence
        let snapshotStore = fixture.snapshotStore

        let draft = SessionConfigurationDraft(
            name: "  Algorithms Study  ",
            goal: "  Solve 3 graph problems  ",
            durationMinutes: 45,
            strictness: .strictSingleApp
        )

        let record = try engine.startSession(from: draft)
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(engine.currentState, .activeLocked)
        XCTAssertEqual(record.name, "Algorithms Study")
        XCTAssertEqual(record.goal, "Solve 3 graph problems")
        XCTAssertEqual(record.startedAt, start)
        XCTAssertEqual(record.scheduledEndAt, start.addingTimeInterval(2700))
        XCTAssertEqual(engine.remainingSeconds, 2700, accuracy: 0.001)
        XCTAssertEqual(engine.progress, 0, accuracy: 0.001)

        let persisted = try persistence.fetchActiveSessions()
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted.first?.sessionID, record.sessionID)

        if case let .validActive(snapshot) = snapshotStore.loadAndValidate(at: start, clock: clock) {
            XCTAssertEqual(snapshot.sessionID, record.sessionID)
            XCTAssertEqual(snapshot.startedAt, start)
            XCTAssertEqual(snapshot.plannedEndAt, start.addingTimeInterval(2700))
        } else {
            XCTFail("Expected valid active snapshot on disk")
        }
    }

    @MainActor
    func testRejectsInvalidConfigurationAndDuplicateActiveSession() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = MockClockSource()
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine

        let invalidDraft = SessionConfigurationDraft(name: "   ", durationMinutes: 2)
        XCTAssertThrowsError(try engine.startSession(from: invalidDraft)) { error in
            guard case .invalidConfiguration = error as? SessionEngineError else {
                return XCTFail("Expected invalidConfiguration error, got \(error)")
            }
        }
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(engine.currentState, .idle)

        let validDraft = SessionConfigurationDraft(name: "Valid Session", durationMinutes: 30)
        _ = try engine.startSession(from: validDraft)

        XCTAssertThrowsError(try engine.startSession(from: validDraft)) { error in
            XCTAssertEqual(error as? SessionEngineError, .conflictingActiveSession)
        }
        XCTAssertTrue(engine.hasActiveSession)
    }

    @MainActor
    func testStartSessionRollsBackCleanlyWhenPersistenceOrSnapshotFails() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = MockClockSource()
        let validDraft = SessionConfigurationDraft(name: "Rollback Check", durationMinutes: 25)

        // 1. SwiftData save failure
        let fixture1 = try makeFixture(snapshotURL: snapshotURL, clock: clock, failPersistenceSave: true)
        let engine1 = fixture1.engine
        let persistence1 = fixture1.persistence
        let snapshotStore1 = fixture1.snapshotStore
        XCTAssertThrowsError(try engine1.startSession(from: validDraft)) { error in
            guard case .persistenceFailed = error as? SessionEngineError else {
                return XCTFail("Expected persistenceFailed error")
            }
        }
        XCTAssertFalse(engine1.hasActiveSession)
        XCTAssertNil(engine1.activeSession)
        XCTAssertNotNil(engine1.lastError)
        XCTAssertEqual(snapshotStore1.loadAndValidate(at: clock.now, clock: clock), .none)
        persistence1.shouldFailSave = false
        XCTAssertTrue(try persistence1.fetchAllSessions().isEmpty)

        // 2. Snapshot write failure rolls back SwiftData record
        let fixture2 = try makeFixture(snapshotURL: snapshotURL, clock: clock, failSnapshotSave: true)
        let engine2 = fixture2.engine
        let persistence2 = fixture2.persistence
        XCTAssertThrowsError(try engine2.startSession(from: validDraft)) { error in
            guard case .snapshotFailed = error as? SessionEngineError else {
                return XCTFail("Expected snapshotFailed error")
            }
        }
        XCTAssertFalse(engine2.hasActiveSession)
        XCTAssertNil(engine2.activeSession)
        XCTAssertNotNil(engine2.lastError)
        XCTAssertTrue(try persistence2.fetchAllSessions().isEmpty)
    }

    @MainActor
    func testDevelopmentDurationOverrideAndAutomaticIdempotentCompletion() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let persistence = fixture.persistence
        let snapshotStore = fixture.snapshotStore

        let draft = SessionConfigurationDraft(name: "Quick Dev Test", durationMinutes: 60)
        let record = try engine.startSession(
            from: draft,
            durationSecondsOverride: DevelopmentDurationOption.tenSeconds.durationSeconds
        )
        XCTAssertEqual(record.durationSeconds, 10)
        XCTAssertEqual(record.scheduledEndAt, start.addingTimeInterval(10))

        // Advance 4 seconds
        clock.advance(seconds: 4)
        engine.recalculate(reason: "Simulated tick")
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(engine.remainingSeconds, 6, accuracy: 0.001)
        XCTAssertEqual(engine.progress, 0.4, accuracy: 0.001)

        // Advance past expiration (delayed callback)
        clock.advance(seconds: 12)
        engine.recalculate(reason: "Delayed tick")

        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertNil(engine.activeSession)
        XCTAssertEqual(engine.currentState, .unlocked)
        XCTAssertEqual(engine.remainingSeconds, 0)
        XCTAssertEqual(engine.progress, 1.0)
        XCTAssertEqual(record.endReason, .completedNormally)
        XCTAssertEqual(record.endedAt, start.addingTimeInterval(10))
        XCTAssertEqual(record.actualFocusedSeconds(asOf: clock.now), 10, accuracy: 0.001)
        XCTAssertEqual(engine.lastCompletedSession?.sessionID, record.sessionID)
        XCTAssertEqual(snapshotStore.loadAndValidate(at: clock.now, clock: clock), .none)

        // Idempotent duplicate completion calls do not fail or create duplicate records.
        let duplicateResult = try engine.completeActiveSession(reason: .completedNormally)
        XCTAssertNil(duplicateResult)
        XCTAssertEqual(try persistence.fetchAllSessions().count, 1)
    }

    @MainActor
    func testNormalCompletionPreservesFocusedTimeDuringBackwardWallClockSkew() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine

        let draft = SessionConfigurationDraft(name: "Clock Skew Immunity", durationMinutes: 25)
        let record = try engine.startSession(from: draft, durationSecondsOverride: 30)

        // Simulate backward wall-clock tamper while continuous uptime completes 30 seconds.
        clock.advance(seconds: 30)
        clock.setWallClockOnly(start.addingTimeInterval(-3600))
        engine.recalculate(reason: "Continuous clock expired")

        XCTAssertEqual(record.state, .unlocked)
        XCTAssertEqual(record.endReason, .completedNormally)
        XCTAssertEqual(record.endedAt, start.addingTimeInterval(30))
        XCTAssertEqual(record.actualFocusedSeconds(asOf: start.addingTimeInterval(30)), 30, accuracy: 0.001)
    }

    @MainActor
    func testEarlyDevelopmentCompletionAndCompletionPersistenceFailureRollback() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let persistence = fixture.persistence
        let snapshotStore = fixture.snapshotStore

        let draft = SessionConfigurationDraft(name: "Early Exit Test", durationMinutes: 30)
        let record = try engine.startSession(from: draft)
        clock.advance(seconds: 120)

        // Simulate persistence failure on completion -> state rolls back cleanly.
        persistence.shouldFailSave = true
        XCTAssertThrowsError(try engine.completeActiveSession(reason: .endedEarlyInDevelopment))
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(record.state, .activeLocked)
        XCTAssertNil(record.endedAt)

        // Succeed after persistence recovers.
        persistence.shouldFailSave = false
        _ = try engine.completeActiveSession(reason: .endedEarlyInDevelopment)
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(record.state, .unlocked)
        XCTAssertEqual(record.endReason, .endedEarlyInDevelopment)
        XCTAssertEqual(record.actualFocusedSeconds(asOf: clock.now), 120, accuracy: 0.001)
        XCTAssertEqual(snapshotStore.loadAndValidate(at: clock.now, clock: clock), .none)
    }

    @MainActor
    func testSleepWakeAndAppLifecycleEvents() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 2_000, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let snapshotStore = fixture.snapshotStore

        let draft = SessionConfigurationDraft(name: "Sleep Wake Session", durationMinutes: 5)
        let record = try engine.startSession(from: draft, durationSecondsOverride: 60)

        clock.advance(seconds: 20)
        engine.handleSystemWillSleep()

        if case let .validActive(snapshot) = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            XCTAssertEqual(snapshot.lastPersistedAt, clock.now)
        } else {
            XCTFail("Expected snapshot persisted before sleep")
        }

        // Wake before expiration
        clock.simulateSleepAndWake(sleepSeconds: 25)
        engine.handleSystemDidWake()
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(engine.remainingSeconds, 15, accuracy: 0.001)

        // Wake after expiration
        clock.simulateSleepAndWake(sleepSeconds: 20)
        engine.handleAppDidBecomeActive()
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(record.state, .unlocked)
        XCTAssertEqual(record.endReason, .completedNormally)
    }

    @MainActor
    func testAppCoordinatorSessionNavigationAndBlockingWhileActive() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = MockClockSource()
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let coordinator = AppCoordinator(sessionEngine: engine)

        XCTAssertFalse(coordinator.visibleSidebarSections.contains(.activeSession))
        XCTAssertTrue(coordinator.visibleSidebarSections.contains(.sessionSetup))

        // Invalid start surfaces error without locking
        coordinator.sessionDraft = SessionConfigurationDraft(name: "", durationMinutes: 25)
        coordinator.startSession()
        XCTAssertNotNil(coordinator.lastErrorMessage)
        XCTAssertFalse(coordinator.isSessionLocked)
        XCTAssertEqual(coordinator.selectedSection, .dashboard)

        // Valid start navigates to activeSession and hides sessionSetup
        coordinator.sessionDraft = SessionConfigurationDraft(name: "Coordinator Flow", durationMinutes: 30)
        coordinator.startSession()
        XCTAssertNil(coordinator.lastErrorMessage)
        XCTAssertTrue(coordinator.isSessionLocked)
        XCTAssertEqual(coordinator.selectedSection, .activeSession)
        XCTAssertTrue(coordinator.visibleSidebarSections.contains(.activeSession))
        XCTAssertFalse(coordinator.visibleSidebarSections.contains(.sessionSetup))

        // Attempting to open setup while active redirects back to activeSession
        coordinator.selectedSection = .dashboard
        coordinator.openNewSession()
        XCTAssertEqual(coordinator.selectedSection, .activeSession)

        // End early in development & dismiss to history
        clock.advance(seconds: 45)
        coordinator.endSessionEarlyInDevelopment()
        XCTAssertFalse(coordinator.isSessionLocked)
        XCTAssertNotNil(engine.lastCompletedSession)

        coordinator.dismissCompletedSession(goToHistory: true)
        XCTAssertNil(engine.lastCompletedSession)
        XCTAssertEqual(coordinator.selectedSection, .history)
        XCTAssertEqual(coordinator.currentState, .idle)
    }

    @MainActor
    func testAutomaticCompletionPersistenceFailureSurfacesErrorThrottlesRetriesAndRecovers() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let persistence = fixture.persistence
        let snapshotStore = fixture.snapshotStore
        let coordinator = AppCoordinator(sessionEngine: engine)

        let record = try engine.startSession(
            from: SessionConfigurationDraft(name: "Retry Check", durationMinutes: 10),
            durationSecondsOverride: 10
        )
        XCTAssertEqual(persistence.saveCallCount, 1)

        // Expire while persistence save fails.
        clock.advance(seconds: 12)
        persistence.shouldFailSave = true
        engine.recalculate(reason: "Scheduled 1s tick", isPeriodicTick: true)

        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(record.state, .activeLocked)
        XCTAssertNil(record.endedAt)
        XCTAssertNotNil(engine.lastError)
        XCTAssertNotNil(coordinator.displayedErrorMessage)
        XCTAssertTrue(coordinator.canRetryPendingCompletion)
        XCTAssertEqual(persistence.saveCallCount, 2)
        if case .expired = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            // Snapshot remains safely preserved on disk.
        } else {
            XCTFail("Expected expired snapshot to remain preserved when completion save fails")
        }

        // Subsequent periodic ticks inside the 15s cooldown must be throttled.
        clock.advance(seconds: 5)
        engine.recalculate(reason: "Scheduled 1s tick", isPeriodicTick: true)
        XCTAssertEqual(persistence.saveCallCount, 2)

        // Explicit retry after persistence recovers completes cleanly and clears error state.
        persistence.shouldFailSave = false
        coordinator.retryPendingCompletion()
        XCTAssertEqual(persistence.saveCallCount, 3)
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertNil(engine.lastError)
        XCTAssertNil(coordinator.displayedErrorMessage)
        XCTAssertFalse(coordinator.canRetryPendingCompletion)
        XCTAssertEqual(record.state, .unlocked)
        XCTAssertEqual(record.endReason, .completedNormally)
        XCTAssertEqual(engine.lastCompletedSession?.sessionID, record.sessionID)
        XCTAssertEqual(snapshotStore.loadAndValidate(at: clock.now, clock: clock), .none)
    }

    @MainActor
    func testCompletionPresentationNavigatesFromOtherSectionsOnlyOnce() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sectionsToTest: [AppNavigationSection] = [.activeSession, .dashboard, .history, .settings]
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let coordinator = AppCoordinator(sessionEngine: engine)

        for (index, section) in sectionsToTest.enumerated() {
            let draft = SessionConfigurationDraft(name: "Section \(section.rawValue) #\(index)", durationMinutes: 10)
            coordinator.sessionDraft = draft
            coordinator.startSession(durationSecondsOverride: 10)
            coordinator.selectedSection = section

            clock.advance(seconds: 15)
            engine.recalculate(reason: "Expired while on \(section.rawValue)")

            XCTAssertEqual(coordinator.selectedSection, .activeSession)
            XCTAssertNotNil(engine.lastCompletedSession)

            // User navigates away without hitting dismiss button -> duplicate completion does not hijack navigation.
            coordinator.selectedSection = .history
            _ = try engine.completeActiveSession(reason: .completedNormally)
            XCTAssertEqual(coordinator.selectedSection, .history)

            coordinator.dismissCompletedSession(goToHistory: false)
            XCTAssertEqual(coordinator.selectedSection, .dashboard)
        }
    }

    @MainActor
    func testScheduledFutureStartIsRejectedInPhase2() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = MockClockSource()
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine

        let scheduledDraft = SessionConfigurationDraft(
            name: "Scheduled Session",
            durationMinutes: 30,
            hasScheduledStart: true,
            scheduledStartAt: clock.now.addingTimeInterval(300)
        )
        XCTAssertThrowsError(try engine.startSession(from: scheduledDraft)) { error in
            guard case .invalidConfiguration = error as? SessionEngineError else {
                return XCTFail("Expected .invalidConfiguration for scheduled start, got \(error)")
            }
        }
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(engine.currentState, .idle)
    }

    @MainActor
    func testSystemLifecycleMonitorHandlesSleepWakeBecomeActiveAndIdempotentTermination() throws {
        let (tempDir, snapshotURL) = makeSnapshotURL()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 1_000, bootSessionID: "BOOT-1")
        let fixture = try makeFixture(snapshotURL: snapshotURL, clock: clock)
        let engine = fixture.engine
        let snapshotStore = fixture.snapshotStore

        let wsCenter = NotificationCenter()
        let appCenter = NotificationCenter()
        let monitor = SystemLifecycleMonitor(
            engine: engine,
            workspaceNotificationCenter: wsCenter,
            appNotificationCenter: appCenter
        )

        let record = try engine.startSession(
            from: SessionConfigurationDraft(name: "Lifecycle Monitor", durationMinutes: 10),
            durationSecondsOverride: 60
        )

        // 1. Sleep notification persists snapshot synchronously on main thread
        clock.advance(seconds: 15)
        wsCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        if case let .validActive(snapshot) = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            XCTAssertEqual(snapshot.lastPersistedAt, clock.now)
        } else {
            XCTFail("Expected snapshot persisted synchronously on willSleepNotification")
        }

        // 2. Wake notification recalculates remaining time
        clock.simulateSleepAndWake(sleepSeconds: 25)
        wsCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(engine.remainingSeconds, 20, accuracy: 0.001)

        // 3. Become active notification detects expiration and completes once
        clock.simulateSleepAndWake(sleepSeconds: 25)
        appCenter.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(record.state, .unlocked)
        XCTAssertEqual(record.endReason, .completedNormally)

        // 4. Duplicate termination notifications/calls are idempotent
        let second = try engine.startSession(
            from: SessionConfigurationDraft(name: "Second Termination Check", durationMinutes: 10),
            durationSecondsOverride: 60
        )
        // Resign active notification dispatches cleanly without terminating active session
        appCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
        XCTAssertTrue(engine.hasActiveSession)

        clock.advance(seconds: 10)
        let firstTerminateTimestamp = clock.now
        appCenter.post(name: NSApplication.willTerminateNotification, object: nil)
        clock.advance(seconds: 5)
        engine.handleAppWillTerminate()

        if case let .validActive(snapshot) = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            XCTAssertEqual(snapshot.sessionID, second.sessionID)
            XCTAssertEqual(snapshot.lastPersistedAt, firstTerminateTimestamp)
        } else {
            XCTFail("Expected snapshot persisted once during idempotent termination handling")
        }

        withExtendedLifetime(monitor) {}
    }
}
