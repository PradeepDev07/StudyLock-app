import SwiftData
import XCTest
@testable import StudyLock

final class SessionClockTests: XCTestCase {
    func testInitialOneSecondAndMultiSecondProgressionWithoutDrift() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let duration: TimeInterval = 60
        let plannedEnd = start.addingTimeInterval(duration)

        let initial = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: duration,
            startedContinuousSeconds: 500,
            startedBootSessionID: "BOOT-1",
            now: start,
            nowContinuousSeconds: 500,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(initial.elapsedSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(initial.remainingSeconds, 60, accuracy: 0.001)
        XCTAssertEqual(initial.progress, 0, accuracy: 0.001)
        XCTAssertFalse(initial.isExpired)

        let oneSecond = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: duration,
            startedContinuousSeconds: 500,
            startedBootSessionID: "BOOT-1",
            now: start.addingTimeInterval(1),
            nowContinuousSeconds: 501,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(oneSecond.elapsedSeconds, 1, accuracy: 0.001)
        XCTAssertEqual(oneSecond.remainingSeconds, 59, accuracy: 0.001)
        XCTAssertEqual(oneSecond.progress, 1.0 / 60.0, accuracy: 0.001)

        // Delayed callback: jump 17.5s at once; remaining time is exact with zero drift.
        let delayed = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: duration,
            startedContinuousSeconds: 500,
            startedBootSessionID: "BOOT-1",
            now: start.addingTimeInterval(17.5),
            nowContinuousSeconds: 517.5,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(delayed.elapsedSeconds, 17.5, accuracy: 0.001)
        XCTAssertEqual(delayed.remainingSeconds, 42.5, accuracy: 0.001)
        XCTAssertEqual(delayed.progress, 17.5 / 60.0, accuracy: 0.001)
        XCTAssertFalse(delayed.isExpired)
    }

    func testExpirationAndNegativeClamping() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let plannedEnd = start.addingTimeInterval(30)

        let exactZero = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: 30,
            startedContinuousSeconds: 100,
            startedBootSessionID: "BOOT-1",
            now: plannedEnd,
            nowContinuousSeconds: 130,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(exactZero.remainingSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(exactZero.progress, 1.0, accuracy: 0.001)
        XCTAssertTrue(exactZero.isExpired)

        let overshoot = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: 30,
            startedContinuousSeconds: 100,
            startedBootSessionID: "BOOT-1",
            now: plannedEnd.addingTimeInterval(120),
            nowContinuousSeconds: 250,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(overshoot.elapsedSeconds, 30, accuracy: 0.001)
        XCTAssertEqual(overshoot.remainingSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(overshoot.progress, 1.0, accuracy: 0.001)
        XCTAssertTrue(overshoot.isExpired)

        // Wall-clock skewed earlier than start when continuous clock unavailable -> clamped safely.
        let negativeSkew = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: 30,
            startedContinuousSeconds: nil,
            startedBootSessionID: nil,
            now: start.addingTimeInterval(-60),
            nowContinuousSeconds: nil,
            nowBootSessionID: nil
        )
        XCTAssertEqual(negativeSkew.elapsedSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(negativeSkew.remainingSeconds, 30, accuracy: 0.001)
        XCTAssertEqual(negativeSkew.progress, 0, accuracy: 0.001)
        XCTAssertFalse(negativeSkew.isExpired)
    }

    func testBackwardWallClockTamperingAndRebootFallback() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let plannedEnd = start.addingTimeInterval(600)

        // Same boot: user rolls wall clock backward by 2 hours, but CLOCK_CONTINUOUS_RAW advanced 120s.
        let sameBootBackwardClock = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: 600,
            startedContinuousSeconds: 1_000,
            startedBootSessionID: "BOOT-1",
            now: start.addingTimeInterval(-7200),
            nowContinuousSeconds: 1_120,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(sameBootBackwardClock.elapsedSeconds, 120, accuracy: 0.001)
        XCTAssertEqual(sameBootBackwardClock.remainingSeconds, 480, accuracy: 0.001)
        XCTAssertFalse(sameBootBackwardClock.isExpired)

        // Different bootSessionID (reboot happened): falls back to wall-clock timestamps.
        let rebooted = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: 600,
            startedContinuousSeconds: 1_000,
            startedBootSessionID: "BOOT-1",
            now: start.addingTimeInterval(450),
            nowContinuousSeconds: 45,
            nowBootSessionID: "BOOT-2"
        )
        XCTAssertEqual(rebooted.elapsedSeconds, 450, accuracy: 0.001)
        XCTAssertEqual(rebooted.remainingSeconds, 150, accuracy: 0.001)
        XCTAssertFalse(rebooted.isExpired)
    }

    func testInvalidDurationEvaluatesSafely() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let invalid = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: start,
            durationSeconds: 0,
            startedContinuousSeconds: nil,
            startedBootSessionID: nil,
            now: start,
            nowContinuousSeconds: nil,
            nowBootSessionID: nil
        )
        XCTAssertEqual(invalid.remainingSeconds, 0)
        XCTAssertEqual(invalid.progress, 1.0)
        XCTAssertTrue(invalid.isExpired)
    }

    func testDurationFormatting() {
        XCTAssertEqual(DurationFormatting.countdownString(for: 0), "00:00")
        XCTAssertEqual(DurationFormatting.countdownString(for: 9.2), "00:10")
        XCTAssertEqual(DurationFormatting.countdownString(for: 65), "01:05")
        XCTAssertEqual(DurationFormatting.countdownString(for: 3661), "1:01:01")
        XCTAssertEqual(DurationFormatting.humanDuration(seconds: 45), "45s")
        XCTAssertEqual(DurationFormatting.humanDuration(seconds: 1500), "25 min")
        XCTAssertEqual(DurationFormatting.humanDuration(seconds: 5400), "1h 30m")
    }

    @MainActor
    func testSessionClockMonitorStartStopPreventsDuplicates() async throws {
        @MainActor
        final class TickCounter {
            var count = 0
        }

        let monitor = SessionClockMonitor()
        let counter = TickCounter()

        monitor.start(tickInterval: .milliseconds(25)) {
            counter.count += 1
        }
        XCTAssertTrue(monitor.isRunning)

        // Calling start again replaces previous task without running duplicate loops.
        monitor.start(tickInterval: .milliseconds(25)) {
            counter.count += 1
        }
        try await Task.sleep(for: .milliseconds(90))
        monitor.stop()
        XCTAssertFalse(monitor.isRunning)

        let countAtStop = counter.count
        XCTAssertGreaterThanOrEqual(countAtStop, 1)

        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(counter.count, countAtStop)
    }

    func testForwardWallClockJumpDoesNotPrematurelyExpireSameBootSession() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let plannedEnd = start.addingTimeInterval(600)

        let forwardJump = SessionTimingCalculator.evaluate(
            startedAt: start,
            plannedEndAt: plannedEnd,
            durationSeconds: 600,
            startedContinuousSeconds: 1_000,
            startedBootSessionID: "BOOT-1",
            now: start.addingTimeInterval(7200),
            nowContinuousSeconds: 1_120,
            nowBootSessionID: "BOOT-1"
        )
        XCTAssertEqual(forwardJump.elapsedSeconds, 120, accuracy: 0.001)
        XCTAssertEqual(forwardJump.remainingSeconds, 480, accuracy: 0.001)
        XCTAssertEqual(forwardJump.progress, 0.2, accuracy: 0.001)
        XCTAssertFalse(forwardJump.isExpired)
    }

    func testSystemClockSourceReturnsContinuousUptimeAndBootSessionID() {
        let systemClock = SystemClockSource()
        let firstUptime = systemClock.continuousUptimeSeconds
        let secondUptime = systemClock.continuousUptimeSeconds
        let bootID = systemClock.bootSessionID

        XCTAssertNotNil(firstUptime)
        XCTAssertNotNil(secondUptime)
        if let firstUptime, let secondUptime {
            XCTAssertGreaterThan(firstUptime, 0)
            XCTAssertGreaterThanOrEqual(secondUptime, firstUptime)
        }
        XCTAssertNotNil(bootID)
        XCTAssertFalse(bootID?.isEmpty ?? true)
    }

    @MainActor
    func testSessionClockMonitorDrivesAutomaticSessionEngineCompletion() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockClockEngineTests-\(UUID().uuidString)", isDirectory: true)
        let snapshotURL = tempDir.appendingPathComponent("active_session.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let persistence = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)
        let engine = SessionEngine(
            persistenceService: persistence,
            snapshotStore: snapshotStore,
            clock: clock,
            tickInterval: .milliseconds(25)
        )

        var completedID: UUID?
        engine.onSessionCompleted = { session in
            completedID = session.sessionID
        }

        let record = try engine.startSession(
            from: SessionConfigurationDraft(name: "Monitor Tick Completion", durationMinutes: 10),
            durationSecondsOverride: 10
        )
        clock.advance(seconds: 12)

        for _ in 0..<80 where completedID == nil {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(completedID, record.sessionID)
        XCTAssertFalse(engine.hasActiveSession)
        XCTAssertEqual(engine.currentState, .unlocked)
        XCTAssertEqual(record.endReason, .completedNormally)
        XCTAssertEqual(snapshotStore.loadAndValidate(at: clock.now, clock: clock), .none)
    }
}
