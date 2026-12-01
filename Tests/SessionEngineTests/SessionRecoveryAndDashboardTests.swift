import SwiftData
import XCTest
@testable import StudyLock

final class SessionRecoveryAndDashboardTests: XCTestCase {
    private func makeTempPaths() -> (tempDir: URL, storeURL: URL, snapshotURL: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockRecoveryTests-\(UUID().uuidString)", isDirectory: true)
        let storeURL = tempDir.appendingPathComponent("StudyLock.store", isDirectory: false)
        let snapshotURL = tempDir.appendingPathComponent("active_session.json", isDirectory: false)
        return (tempDir, storeURL, snapshotURL)
    }

    // Scenario A: Normal restart across disk-backed SwiftData & disk-backed snapshot.
    @MainActor
    func testScenarioANormalAppRestartRestoresActiveSessionWithRealElapsedTime() throws {
        let (tempDir, storeURL, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let sessionID: UUID

        do {
            let clock1 = MockClockSource(now: start, continuousUptimeSeconds: 5_000, bootSessionID: "BOOT-1")
            let container1 = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
            let engine1 = SessionEngine(
                persistenceService: SwiftDataSessionPersistenceService(modelContext: container1.mainContext),
                snapshotStore: ActiveSessionSnapshotStore(fileURL: snapshotURL),
                clock: clock1,
                tickInterval: .seconds(60)
            )
            let record = try engine1.startSession(
                from: SessionConfigurationDraft(name: "Restart Test", goal: "Survive quit", durationMinutes: 30)
            )
            sessionID = record.sessionID
            clock1.advance(seconds: 300)
            engine1.handleAppWillTerminate()
        }

        // Reopen fresh container & fresh engine 10 minutes after original start.
        let clock2 = MockClockSource(
            now: start.addingTimeInterval(600),
            continuousUptimeSeconds: 5_600,
            bootSessionID: "BOOT-1"
        )
        let container2 = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let engine2 = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container2.mainContext),
            snapshotStore: ActiveSessionSnapshotStore(fileURL: snapshotURL),
            clock: clock2,
            tickInterval: .seconds(60)
        )
        let coordinator = AppCoordinator(sessionEngine: engine2)
        coordinator.performLaunchRecovery()

        XCTAssertTrue(engine2.hasActiveSession)
        XCTAssertEqual(engine2.activeSession?.sessionID, sessionID)
        XCTAssertEqual(engine2.remainingSeconds, 1200, accuracy: 0.001)
        XCTAssertEqual(engine2.progress, 600.0 / 1800.0, accuracy: 0.001)
        XCTAssertEqual(coordinator.selectedSection, .activeSession)
    }

    // Scenario B: Session expires while app is closed -> automatically completed on relaunch.
    @MainActor
    func testScenarioBExpiredSessionWhileAppClosedCompletesAutomaticallyOnLaunch() throws {
        let (tempDir, storeURL, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let sessionID: UUID

        do {
            let clock1 = MockClockSource(now: start, continuousUptimeSeconds: 1_000, bootSessionID: "BOOT-1")
            let container1 = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
            let engine1 = SessionEngine(
                persistenceService: SwiftDataSessionPersistenceService(modelContext: container1.mainContext),
                snapshotStore: ActiveSessionSnapshotStore(fileURL: snapshotURL),
                clock: clock1,
                tickInterval: .seconds(60)
            )
            let record = try engine1.startSession(
                from: SessionConfigurationDraft(name: "Overnight Study", durationMinutes: 20),
                durationSecondsOverride: 60
            )
            sessionID = record.sessionID
            engine1.handleAppWillTerminate()
        }

        // Relaunch after reboot and past plannedEndAt.
        let clock2 = MockClockSource(
            now: start.addingTimeInterval(3600),
            continuousUptimeSeconds: 120,
            bootSessionID: "BOOT-2"
        )
        let container2 = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let persistence2 = SwiftDataSessionPersistenceService(modelContext: container2.mainContext)
        let snapshotStore2 = ActiveSessionSnapshotStore(fileURL: snapshotURL)
        let engine2 = SessionEngine(
            persistenceService: persistence2,
            snapshotStore: snapshotStore2,
            clock: clock2,
            tickInterval: .seconds(60)
        )
        let coordinator = AppCoordinator(sessionEngine: engine2)
        coordinator.performLaunchRecovery()

        XCTAssertFalse(engine2.hasActiveSession)
        XCTAssertEqual(engine2.currentState, .unlocked)
        XCTAssertEqual(engine2.lastCompletedSession?.sessionID, sessionID)
        XCTAssertEqual(engine2.lastCompletedSession?.endReason, .recoveredExpired)
        XCTAssertEqual(engine2.lastCompletedSession?.endedAt, start.addingTimeInterval(60))
        XCTAssertEqual(coordinator.selectedSection, .activeSession)
        XCTAssertEqual(snapshotStore2.loadAndValidate(at: clock2.now, clock: clock2), .none)
        XCTAssertTrue(try persistence2.fetchActiveSessions().isEmpty)

        // Subsequent launch must not re-complete or duplicate.
        let engine3 = SessionEngine(
            persistenceService: persistence2,
            snapshotStore: snapshotStore2,
            clock: clock2,
            tickInterval: .seconds(60)
        )
        XCTAssertEqual(engine3.recoverOnLaunch(), .none)
        XCTAssertEqual(try persistence2.fetchAllSessions().count, 1)
    }

    // Scenario D: Crash recovery reconstructs missing SwiftData record from snapshot,
    // and cleans up stale snapshot if crash occurred right after SwiftData marked completion.
    @MainActor
    func testScenarioDCrashRecoveryReconstructsMissingRecordAndCleansStaleSnapshot() throws {
        let (tempDir, storeURL, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start.addingTimeInterval(20), continuousUptimeSeconds: 520, bootSessionID: "BOOT-1")
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)
        let crashedID = UUID()

        try snapshotStore.save(
            ActiveSessionSnapshot(
                sessionID: crashedID,
                name: "Crashed Session",
                goal: "Recover safely",
                durationSeconds: 60,
                strictness: .standardMultiApp,
                state: .activeLocked,
                startedAt: start,
                plannedEndAt: start.addingTimeInterval(60),
                lastPersistedAt: start,
                startedContinuousSeconds: 500,
                bootSessionID: "BOOT-1"
            )
        )

        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let persistence = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )

        let outcome = engine.recoverOnLaunch()
        XCTAssertEqual(outcome, .restoredActive(sessionID: crashedID))
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(engine.remainingSeconds, 40, accuracy: 0.001)
        XCTAssertNotNil(try persistence.fetchSession(id: crashedID))

        // Now simulate crash after SwiftData completion but before snapshot file removal.
        let completedID = UUID()
        let completedRecord = StudySessionRecord(
            sessionID: completedID,
            name: "Already Completed",
            durationSeconds: 60,
            state: .unlocked,
            startedAt: start,
            scheduledEndAt: start.addingTimeInterval(60),
            endedAt: start.addingTimeInterval(60),
            endReason: .completedNormally
        )
        try persistence.insert(completedRecord)
        try persistence.save()

        let container2 = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let persistence2 = SwiftDataSessionPersistenceService(modelContext: container2.mainContext)
        try persistence2.insert(
            StudySessionRecord(
                sessionID: completedID,
                name: "Already Completed",
                durationSeconds: 60,
                state: .unlocked,
                startedAt: start,
                scheduledEndAt: start.addingTimeInterval(60),
                endedAt: start.addingTimeInterval(60),
                endReason: .completedNormally
            )
        )
        try persistence2.save()
        try snapshotStore.save(
            ActiveSessionSnapshot(
                sessionID: completedID,
                name: "Already Completed",
                durationSeconds: 60,
                strictness: .standardMultiApp,
                state: .activeLocked,
                startedAt: start,
                plannedEndAt: start.addingTimeInterval(60),
                lastPersistedAt: start
            )
        )

        let engine2 = SessionEngine(
            persistenceService: persistence2,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )
        XCTAssertEqual(engine2.recoverOnLaunch(), .none)
        XCTAssertFalse(engine2.hasActiveSession)
        XCTAssertEqual(snapshotStore.loadAndValidate(at: clock.now, clock: clock), .none)
    }

    // Scenario E: Corrupted / invalid / unsupported snapshot recovery enters safe idle state.
    @MainActor
    func testScenarioECorruptedAndInvalidSnapshotsRecoverSafelyWithoutFalseActiveSession() throws {
        let (tempDir, _, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let clock = MockClockSource()
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)

        let invalidPayloads: [Data] = [
            Data(),
            Data("{not-valid-json".utf8),
            Data("""
            {
              "schemaVersion": 999,
              "sessionID": "\(UUID().uuidString)",
              "name": "Future Version",
              "goal": "",
              "durationSeconds": 60,
              "strictness": "standardMultiApp",
              "state": "ACTIVE_LOCKED",
              "startedAt": "2023-11-14T22:13:20Z",
              "plannedEndAt": "2023-11-14T22:14:20Z",
              "lastPersistedAt": "2023-11-14T22:13:20Z"
            }
            """.utf8),
            Data("""
            {
              "schemaVersion": 1,
              "sessionID": "\(UUID().uuidString)",
              "name": "   ",
              "goal": "",
              "durationSeconds": 60,
              "strictness": "standardMultiApp",
              "state": "ACTIVE_LOCKED",
              "startedAt": "2023-11-14T22:13:20Z",
              "plannedEndAt": "2023-11-14T22:14:20Z",
              "lastPersistedAt": "2023-11-14T22:13:20Z"
            }
            """.utf8),
            Data("""
            {
              "schemaVersion": 1,
              "sessionID": "\(UUID().uuidString)",
              "name": "Unlocked Snapshot",
              "goal": "",
              "durationSeconds": 60,
              "strictness": "standardMultiApp",
              "state": "UNLOCKED",
              "startedAt": "2023-11-14T22:13:20Z",
              "plannedEndAt": "2023-11-14T22:14:20Z",
              "lastPersistedAt": "2023-11-14T22:13:20Z"
            }
            """.utf8)
        ]

        for payload in invalidPayloads {
            try payload.write(to: snapshotURL, options: [.atomic])
            let container = try PersistenceContainer.makeContainer(inMemory: true)
            let engine = SessionEngine(
                persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
                snapshotStore: snapshotStore,
                clock: clock,
                tickInterval: .seconds(60)
            )
            let outcome = engine.recoverOnLaunch()
            guard case .recoveredFromInvalidSnapshot = outcome else {
                return XCTFail("Expected .recoveredFromInvalidSnapshot, got \(outcome)")
            }
            XCTAssertFalse(engine.hasActiveSession)
            XCTAssertEqual(engine.currentState, .idle)
            XCTAssertEqual(engine.remainingSeconds, 0)
            XCTAssertNotNil(engine.recoveryNotice)
            XCTAssertEqual(snapshotStore.loadAndValidate(at: clock.now, clock: clock), .none)
        }
    }

    @MainActor
    func testReconcilesConflictingDuplicateActiveRecords() throws {
        let (tempDir, _, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start.addingTimeInterval(100), continuousUptimeSeconds: 5_100, bootSessionID: "BOOT-1")
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let persistence = SwiftDataSessionPersistenceService(modelContext: container.mainContext)

        let older = StudySessionRecord(
            name: "Older Conflict",
            durationSeconds: 600,
            state: .activeLocked,
            startedAt: start.addingTimeInterval(-400),
            scheduledEndAt: start.addingTimeInterval(200)
        )
        let newer = StudySessionRecord(
            name: "Newer Active",
            durationSeconds: 1800,
            state: .activeLocked,
            startedAt: start,
            scheduledEndAt: start.addingTimeInterval(1800)
        )
        try persistence.insert(older)
        try persistence.insert(newer)
        try persistence.save()

        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: ActiveSessionSnapshotStore(fileURL: snapshotURL),
            clock: clock,
            tickInterval: .seconds(60)
        )
        let outcome = engine.recoverOnLaunch()
        XCTAssertEqual(outcome, .restoredActive(sessionID: newer.sessionID))
        XCTAssertEqual(try persistence.fetchActiveSessions().count, 1)
        XCTAssertEqual(older.state, .unlocked)
        XCTAssertEqual(older.endReason, .recoveredExpired)
    }

    @MainActor
    func testDashboardMetricsExcludesActiveUnstartedCancelledAndYesterday() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!

        let emptyMetrics = DashboardMetrics.compute(from: [], now: now, calendar: calendar)
        XCTAssertEqual(emptyMetrics.todayStudySeconds, 0)
        XCTAssertEqual(emptyMetrics.todayCompletedCount, 0)
        XCTAssertEqual(emptyMetrics.totalCompletedCount, 0)

        let completedToday = StudySessionRecord(
            name: "Completed Today",
            durationSeconds: 1800,
            state: .unlocked,
            startedAt: now.addingTimeInterval(-2000),
            scheduledEndAt: now.addingTimeInterval(-200),
            endedAt: now.addingTimeInterval(-200),
            endReason: .completedNormally
        )
        let earlyToday = StudySessionRecord(
            name: "Ended Early",
            durationSeconds: 1800,
            state: .unlocked,
            startedAt: now.addingTimeInterval(-600),
            scheduledEndAt: now.addingTimeInterval(1200),
            endedAt: now.addingTimeInterval(-300),
            endReason: .endedEarlyInDevelopment
        )
        let activeSession = StudySessionRecord(
            name: "Still Active",
            durationSeconds: 1800,
            state: .activeLocked,
            startedAt: now.addingTimeInterval(-100),
            scheduledEndAt: now.addingTimeInterval(1700)
        )
        let cancelledSession = StudySessionRecord(
            name: "Cancelled",
            durationSeconds: 1800,
            state: .unlocked,
            startedAt: now.addingTimeInterval(-500),
            endedAt: now.addingTimeInterval(-500),
            endReason: .cancelledBeforeStart
        )
        let unstartedSession = StudySessionRecord(
            name: "Unstarted",
            durationSeconds: 1800,
            state: .unlocked,
            startedAt: nil,
            endedAt: now
        )
        let completedYesterday = StudySessionRecord(
            name: "Yesterday",
            durationSeconds: 1200,
            state: .unlocked,
            startedAt: yesterday.addingTimeInterval(-1200),
            scheduledEndAt: yesterday,
            endedAt: yesterday,
            endReason: .completedNormally
        )

        let metrics = DashboardMetrics.compute(
            from: [completedToday, earlyToday, activeSession, cancelledSession, unstartedSession, completedYesterday],
            now: now,
            calendar: calendar
        )

        // Today focused = 1800s (completed) + 300s (ended early) = 2100s
        XCTAssertEqual(metrics.todayStudySeconds, 2100, accuracy: 0.001)
        XCTAssertEqual(metrics.todayStudyMinutes, 35)
        XCTAssertEqual(metrics.todayCompletedCount, 1)
        XCTAssertEqual(metrics.todayEndedEarlyCount, 1)
        XCTAssertEqual(metrics.totalCompletedCount, 2)
        XCTAssertEqual(metrics.totalStudySeconds, 3300, accuracy: 0.001)
    }

    @MainActor
    func testRecoverWithCorruptedSnapshotAndValidPersistedActiveRecordRepairsSnapshot() throws {
        let (tempDir, _, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try Data("{corrupt-json".utf8).write(to: snapshotURL, options: [.atomic])

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start.addingTimeInterval(300), continuousUptimeSeconds: 1_300, bootSessionID: "BOOT-1")
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let persistence = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)

        let active = StudySessionRecord(
            name: "Active With Corrupt Snapshot",
            goal: "Repair snapshot",
            durationSeconds: 1800,
            state: .activeLocked,
            startedAt: start,
            scheduledEndAt: start.addingTimeInterval(1800)
        )
        try persistence.insert(active)
        try persistence.save()

        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )
        let outcome = engine.recoverOnLaunch()

        XCTAssertEqual(outcome, .restoredActive(sessionID: active.sessionID))
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(active.startedAt, start)
        XCTAssertEqual(active.scheduledEndAt, start.addingTimeInterval(1800))
        XCTAssertEqual(engine.remainingSeconds, 1500, accuracy: 0.001)
        XCTAssertNotNil(engine.recoveryNotice)
        if case let .validActive(repaired) = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            XCTAssertEqual(repaired.sessionID, active.sessionID)
        } else {
            XCTFail("Expected repaired snapshot on disk")
        }
    }

    @MainActor
    func testRecoverWithMissingSnapshotAndActiveRecordRestoresAndRewritesSnapshot() throws {
        let (tempDir, _, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start.addingTimeInterval(120), continuousUptimeSeconds: 5_000, bootSessionID: "BOOT-1")
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let persistence = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)

        let active = StudySessionRecord(
            name: "Missing Snapshot Active",
            durationSeconds: 600,
            state: .activeLocked,
            startedAt: start,
            scheduledEndAt: start.addingTimeInterval(600)
        )
        try persistence.insert(active)
        try persistence.save()

        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )
        let outcome = engine.recoverOnLaunch()

        XCTAssertEqual(outcome, .restoredActive(sessionID: active.sessionID))
        XCTAssertTrue(engine.hasActiveSession)
        XCTAssertEqual(engine.remainingSeconds, 480, accuracy: 0.001)
        XCTAssertEqual(active.startedAt, start)
        if case let .validActive(rewritten) = snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
            XCTAssertEqual(rewritten.sessionID, active.sessionID)
            XCTAssertEqual(rewritten.startedAt, start)
        } else {
            XCTFail("Expected snapshot rewritten on disk")
        }
    }

    @MainActor
    func testRecoverWithMissingStartedAtAndFetchFailureAndSnapshotFailure() throws {
        let (tempDir, _, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clock = MockClockSource()
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let persistence = ConfigurablePersistenceService(modelContext: container.mainContext)
        let snapshotStore = ConfigurableSnapshotStore(fileURL: snapshotURL)

        // 1. Missing startedAt record reconciles cleanly to cancelledBeforeStart
        let broken = StudySessionRecord(
            name: "Missing Start Timestamp",
            durationSeconds: 600,
            state: .activeLocked,
            startedAt: nil
        )
        try persistence.insert(broken)
        try persistence.save()

        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )
        let outcome = engine.recoverOnLaunch()
        guard case .recoveredFromInvalidSnapshot = outcome else {
            return XCTFail("Expected .recoveredFromInvalidSnapshot, got \(outcome)")
        }
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(broken.state, .unlocked)
        XCTAssertEqual(broken.endReason, .cancelledBeforeStart)
        XCTAssertNotNil(engine.recoveryNotice)

        // 2. fetchActiveSessions() failure surfaces .failed and coordinator error
        persistence.shouldFailFetchActive = true
        let coordinator = AppCoordinator(sessionEngine: engine)
        coordinator.performLaunchRecovery()
        XCTAssertNotNil(engine.lastError)
        XCTAssertNotNil(coordinator.displayedErrorMessage)
        persistence.shouldFailFetchActive = false

        // 3. Duplicate active reconciliation persistence failure rolls back and returns .failed
        let dup1 = StudySessionRecord(
            name: "Dup 1",
            durationSeconds: 600,
            state: .activeLocked,
            startedAt: clock.now.addingTimeInterval(-100),
            scheduledEndAt: clock.now.addingTimeInterval(500)
        )
        let dup2 = StudySessionRecord(
            name: "Dup 2",
            durationSeconds: 600,
            state: .activeLocked,
            startedAt: clock.now.addingTimeInterval(-50),
            scheduledEndAt: clock.now.addingTimeInterval(550)
        )
        try persistence.insert(dup1)
        try persistence.insert(dup2)
        try persistence.save()

        persistence.shouldFailSave = true
        let failedReconcile = engine.recoverOnLaunch()
        guard case .failed = failedReconcile else {
            return XCTFail("Expected .failed when duplicate reconciliation save fails, got \(failedReconcile)")
        }
        XCTAssertEqual(dup1.state, .activeLocked)
        XCTAssertNil(dup1.endedAt)
        XCTAssertNotNil(engine.lastError)
        persistence.shouldFailSave = false

        // 4. Snapshot write failure during active record fallback still restores active session and surfaces error
        try? FileManager.default.removeItem(at: snapshotURL)
        snapshotStore.shouldFailSave = true
        let snapshotFailOutcome = engine.recoverOnLaunch()
        XCTAssertEqual(snapshotFailOutcome, .restoredActive(sessionID: dup2.sessionID))
        XCTAssertTrue(engine.hasActiveSession)
        guard case .snapshotFailed = engine.lastError else {
            return XCTFail("Expected .snapshotFailed on engine.lastError, got \(String(describing: engine.lastError))")
        }
        XCTAssertNotNil(engine.recoveryNotice)
    }

    @MainActor
    func testStartSessionRejectsSnapshotOnlyConflictWithoutSwiftDataRecord() throws {
        let (tempDir, _, snapshotURL) = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start.addingTimeInterval(10), continuousUptimeSeconds: 510, bootSessionID: "BOOT-1")
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)
        try snapshotStore.save(
            ActiveSessionSnapshot(
                sessionID: UUID(),
                name: "Orphan Snapshot",
                durationSeconds: 600,
                strictness: .standardMultiApp,
                state: .activeLocked,
                startedAt: start,
                plannedEndAt: start.addingTimeInterval(600),
                lastPersistedAt: start,
                startedContinuousSeconds: 500,
                bootSessionID: "BOOT-1"
            )
        )

        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let engine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .seconds(60)
        )

        XCTAssertThrowsError(
            try engine.startSession(from: SessionConfigurationDraft(name: "Conflicting Start", durationMinutes: 25))
        ) { error in
            XCTAssertEqual(error as? SessionEngineError, .conflictingActiveSession)
        }
        XCTAssertFalse(engine.hasActiveSession)
    }
}
