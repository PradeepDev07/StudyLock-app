import Foundation
import Observation
import os

enum SessionRecoveryOutcome: Equatable {
    case none
    case restoredActive(sessionID: UUID)
    case completedExpired(sessionID: UUID)
    case recoveredFromInvalidSnapshot(reason: String)
    case failed(SessionEngineError)
}

struct DashboardMetrics: Equatable, Sendable {
    let todayStudySeconds: TimeInterval
    let todayCompletedCount: Int
    let todayEndedEarlyCount: Int
    let totalCompletedCount: Int
    let totalStudySeconds: TimeInterval

    var todayStudyMinutes: Int {
        Int(todayStudySeconds / 60)
    }

    static func compute(
        from sessions: [StudySessionRecord],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DashboardMetrics {
        let finishedSessions = sessions.filter { session in
            guard !session.state.isLocked, session.state == .unlocked else { return false }
            guard session.startedAt != nil, session.endedAt != nil else { return false }
            guard session.endReason != .cancelledBeforeStart else { return false }
            return true
        }

        let completedSessions = finishedSessions.filter { session in
            switch session.endReason {
            case .completedNormally, .recoveredExpired, .none:
                true
            case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart:
                false
            }
        }

        let finishedToday = finishedSessions.filter { session in
            let referenceDate = session.endedAt ?? session.startedAt ?? session.createdAt
            return calendar.isDate(referenceDate, inSameDayAs: now)
        }

        let completedToday = finishedToday.filter { session in
            switch session.endReason {
            case .completedNormally, .recoveredExpired, .none:
                true
            case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart:
                false
            }
        }

        let endedEarlyTodayCount = finishedToday.count - completedToday.count

        let todaySeconds = finishedToday.reduce(0.0) { partial, session in
            partial + session.actualFocusedSeconds(asOf: now)
        }

        let totalSeconds = finishedSessions.reduce(0.0) { partial, session in
            partial + session.actualFocusedSeconds(asOf: now)
        }

        return DashboardMetrics(
            todayStudySeconds: todaySeconds,
            todayCompletedCount: completedToday.count,
            todayEndedEarlyCount: endedEarlyTodayCount,
            totalCompletedCount: completedSessions.count,
            totalStudySeconds: totalSeconds
        )
    }
}

/// Core session execution, timestamp countdown, persistence, and crash/restart recovery engine.
/// Decoupled from SwiftUI views; all state mutations are isolated to `@MainActor`.
@MainActor
@Observable
final class SessionEngine {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "SessionEngine")

    private(set) var stateMachine = SessionStateMachine(initialState: .idle)
    private(set) var activeSession: StudySessionRecord?
    private(set) var lastCompletedSession: StudySessionRecord?
    private(set) var remainingSeconds: TimeInterval = 0
    private(set) var progress: Double = 0
    var recoveryNotice: String?
    var lastError: SessionEngineError?

    private let persistenceService: any SessionPersistenceProviding
    private let snapshotStore: any ActiveSessionSnapshotStoring
    private let clock: any ClockSource
    private let clockMonitor: SessionClockMonitor
    private let tickInterval: Duration

    private var activeStartContinuousSeconds: TimeInterval?
    private var activeBootSessionID: String?

    var hasActiveSession: Bool {
        activeSession != nil && stateMachine.currentState.isLocked
    }

    var currentState: SessionState {
        stateMachine.currentState
    }

    init(
        persistenceService: any SessionPersistenceProviding,
        snapshotStore: any ActiveSessionSnapshotStoring = ActiveSessionSnapshotStore(),
        clock: any ClockSource = SystemClockSource(),
        clockMonitor: SessionClockMonitor = SessionClockMonitor(),
        tickInterval: Duration = .seconds(1)
    ) {
        self.persistenceService = persistenceService
        self.snapshotStore = snapshotStore
        self.clock = clock
        self.clockMonitor = clockMonitor
        self.tickInterval = tickInterval
    }

    func enterConfiguration() {
        lastCompletedSession = nil
        guard stateMachine.currentState == .idle || stateMachine.currentState == .unlocked else { return }
        do {
            _ = try stateMachine.transition(to: .configuring, reason: "Entered session setup", at: clock.now)
        } catch {
            Self.logger.error("Failed transition to configuring: \(error.localizedDescription, privacy: .public)")
        }
    }

    func cancelConfiguration() {
        guard stateMachine.currentState == .configuring else { return }
        do {
            _ = try stateMachine.transition(to: .idle, reason: "Cancelled session setup", at: clock.now)
        } catch {
            Self.logger.error("Failed transition to idle: \(error.localizedDescription, privacy: .public)")
        }
    }

    func clearCompletedBanner() {
        lastCompletedSession = nil
        if stateMachine.currentState == .unlocked {
            do {
                _ = try stateMachine.transition(to: .idle, reason: "Acknowledged completion", at: clock.now)
            } catch {
                Self.logger.error("Failed transition to idle after completion: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @discardableResult
    func startSession(
        from draft: SessionConfigurationDraft,
        durationSecondsOverride: TimeInterval? = nil
    ) throws -> StudySessionRecord {
        lastError = nil

        guard activeSession == nil, !stateMachine.currentState.isLocked else {
            let error = SessionEngineError.conflictingActiveSession
            lastError = error
            throw error
        }

        do {
            let persistedActive = try persistenceService.fetchActiveSessions()
            if !persistedActive.isEmpty {
                let error = SessionEngineError.conflictingActiveSession
                lastError = error
                throw error
            }
        } catch let engineError as SessionEngineError {
            throw engineError
        } catch {
            let mapped = SessionEngineError.persistenceFailed(error.localizedDescription)
            lastError = mapped
            throw mapped
        }

        switch snapshotStore.loadAndValidate(at: clock.now, clock: clock) {
        case .validActive, .expired:
            let error = SessionEngineError.conflictingActiveSession
            lastError = error
            throw error
        case .none, .invalid:
            break
        }

        let startedAt = clock.now
        let record: StudySessionRecord
        do {
            record = try StudySessionRecord.create(
                from: draft,
                durationSecondsOverride: durationSecondsOverride,
                state: .activeLocked,
                now: startedAt
            )
        } catch let validationError as SessionRecordValidationError {
            let mapped: SessionEngineError
            switch validationError {
            case let .invalidConfiguration(errors):
                mapped = .invalidConfiguration(errors)
            }
            lastError = mapped
            throw mapped
        } catch {
            let mapped = SessionEngineError.invalidConfiguration([error.localizedDescription])
            lastError = mapped
            throw mapped
        }

        let plannedEndAt = startedAt.addingTimeInterval(record.durationSeconds)
        let startedContinuous = clock.continuousUptimeSeconds
        let bootID = clock.bootSessionID

        record.startedAt = startedAt
        record.scheduledEndAt = plannedEndAt

        do {
            try persistenceService.insert(record)
            try persistenceService.save()
        } catch {
            do {
                try persistenceService.delete(record)
            } catch let cleanupError {
                Self.logger.error("Failed to clean up session record after save failure: \(cleanupError.localizedDescription, privacy: .public)")
            }
            let mapped = SessionEngineError.persistenceFailed(error.localizedDescription)
            lastError = mapped
            Self.logger.error("Session start persistence failed: \(mapped.localizedDescription, privacy: .public)")
            throw mapped
        }

        let snapshot = ActiveSessionSnapshot(
            sessionID: record.sessionID,
            name: record.name,
            goal: record.goal,
            durationSeconds: record.durationSeconds,
            strictness: record.strictness,
            state: .activeLocked,
            startedAt: startedAt,
            plannedEndAt: plannedEndAt,
            lastPersistedAt: startedAt,
            startedContinuousSeconds: startedContinuous,
            bootSessionID: bootID
        )

        do {
            try snapshotStore.save(snapshot)
        } catch {
            do {
                try persistenceService.delete(record)
                try persistenceService.save()
            } catch let cleanupError {
                Self.logger.error("Failed to roll back SwiftData record after snapshot failure: \(cleanupError.localizedDescription, privacy: .public)")
            }
            let mapped = SessionEngineError.snapshotFailed(error.localizedDescription)
            lastError = mapped
            Self.logger.error("Session start snapshot failed: \(mapped.localizedDescription, privacy: .public)")
            throw mapped
        }

        do {
            if stateMachine.currentState == .unlocked {
                _ = try stateMachine.transition(to: .configuring, reason: "Starting new session", at: startedAt)
            }
            _ = try stateMachine.transition(to: .starting, reason: "Session validated and persisted", at: startedAt)
            _ = try stateMachine.transition(to: .activeLocked, reason: "Active session started", at: startedAt)
        } catch {
            // Alignment safeguard in case external state differed; snapshot & record already validated.
            Self.logger.warning("State machine aligned to activeLocked after unexpected transition error: \(error.localizedDescription, privacy: .public)")
            stateMachine = SessionStateMachine(initialState: .activeLocked)
        }

        activeSession = record
        lastCompletedSession = nil
        activeStartContinuousSeconds = startedContinuous
        activeBootSessionID = bootID
        recoveryNotice = nil

        updateTimingMetrics(for: record)
        startClock()
        return record
    }

    func recalculate(reason: String = "Clock tick") {
        guard let session = activeSession, stateMachine.currentState == .activeLocked else {
            return
        }

        let evaluation = updateTimingMetrics(for: session)
        if evaluation.isExpired {
            Self.logger.info("Active session expired (\(reason, privacy: .public)); completing session.")
            do {
                try completeActiveSession(reason: .completedNormally)
            } catch let engineError as SessionEngineError {
                lastError = engineError
            } catch {
                lastError = .persistenceFailed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    func completeActiveSession(reason: SessionEndReason = .completedNormally) throws -> StudySessionRecord? {
        guard let session = activeSession else {
            return nil
        }

        if session.endedAt != nil && session.state == .unlocked {
            clockMonitor.stop()
            do {
                try snapshotStore.clear()
            } catch {
                Self.logger.error("Failed to clear snapshot during idempotent completion: \(error.localizedDescription, privacy: .public)")
            }
            activeSession = nil
            return session
        }

        guard stateMachine.currentState == .activeLocked || stateMachine.currentState == .expired else {
            let error = SessionEngineError.invalidStateTransition(
                "Cannot complete session from state \(stateMachine.currentState.rawValue)."
            )
            lastError = error
            throw error
        }

        clockMonitor.stop()

        let startedAt = session.startedAt ?? clock.now
        let plannedEndAt = session.scheduledEndAt ?? startedAt.addingTimeInterval(session.durationSeconds)
        let evaluation = SessionTimingCalculator.evaluate(
            startedAt: startedAt,
            plannedEndAt: plannedEndAt,
            durationSeconds: session.durationSeconds,
            startedContinuousSeconds: activeStartContinuousSeconds,
            startedBootSessionID: activeBootSessionID,
            now: clock.now,
            nowContinuousSeconds: clock.continuousUptimeSeconds,
            nowBootSessionID: clock.bootSessionID
        )

        let completionTime: Date
        switch reason {
        case .completedNormally, .recoveredExpired:
            completionTime = evaluation.isExpired ? plannedEndAt : min(max(startedAt, clock.now), plannedEndAt)
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart:
            completionTime = max(startedAt, clock.now)
        }

        let previousEndedAt = session.endedAt
        let previousState = session.state
        let previousEndReason = session.endReason

        session.endedAt = completionTime
        session.state = .unlocked
        session.endReason = reason

        do {
            try persistenceService.save()
        } catch {
            session.endedAt = previousEndedAt
            session.state = previousState
            session.endReason = previousEndReason
            if previousState == .activeLocked {
                startClock()
            }
            let mapped = SessionEngineError.persistenceFailed(error.localizedDescription)
            lastError = mapped
            Self.logger.error("Session completion persistence failed: \(mapped.localizedDescription, privacy: .public)")
            throw mapped
        }

        do {
            try snapshotStore.clear()
        } catch {
            Self.logger.error("Snapshot cleanup failed after completion: \(error.localizedDescription, privacy: .public)")
            recoveryNotice = "Session completed, but snapshot cleanup failed: \(error.localizedDescription)"
        }

        do {
            if reason == .endedEarlyInDevelopment || reason == .guardianUnlocked {
                _ = try stateMachine.transition(to: .guardianAuth, reason: "Development early exit", at: clock.now)
                _ = try stateMachine.transition(
                    to: .unlocked,
                    reason: reason.displayTitle,
                    at: clock.now,
                    guardianVerified: true
                )
            } else {
                if stateMachine.currentState == .activeLocked {
                    _ = try stateMachine.transition(to: .expired, reason: "Session duration elapsed", at: clock.now)
                }
                _ = try stateMachine.transition(to: .unlocked, reason: reason.displayTitle, at: clock.now)
            }
        } catch {
            Self.logger.warning("State machine aligned to unlocked during completion: \(error.localizedDescription, privacy: .public)")
            stateMachine = SessionStateMachine(initialState: .unlocked)
        }

        lastCompletedSession = session
        activeSession = nil
        activeStartContinuousSeconds = nil
        activeBootSessionID = nil
        remainingSeconds = 0
        progress = reason == .completedNormally || reason == .recoveredExpired ? 1.0 : session.actualFocusedSeconds(asOf: completionTime) / max(1, session.durationSeconds)
        return session
    }

    @discardableResult
    func recoverOnLaunch() -> SessionRecoveryOutcome {
        clockMonitor.stop()
        lastError = nil

        let persistedActive: [StudySessionRecord]
        do {
            persistedActive = try persistenceService.fetchActiveSessions()
        } catch {
            let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
            lastError = mapped
            Self.logger.error("Launch recovery failed fetching active sessions: \(mapped.localizedDescription, privacy: .public)")
            return .failed(mapped)
        }

        let snapshotResult = snapshotStore.loadAndValidate(at: clock.now, clock: clock)

        switch snapshotResult {
        case let .invalid(reason):
            var clearFailureNote: String?
            do {
                try snapshotStore.clear()
            } catch {
                Self.logger.error("Failed clearing invalid snapshot: \(error.localizedDescription, privacy: .public)")
                clearFailureNote = " Failed to remove invalid snapshot file: \(error.localizedDescription)."
            }
            if let fallbackRecord = selectNewestValidRecord(from: persistedActive) {
                reconcileDuplicateActiveRecords(keeping: fallbackRecord.sessionID, among: persistedActive)
                return restoreOrExpireRecord(fallbackRecord, continuousSeconds: nil, bootSessionID: nil, extraNotice: "Repaired invalid snapshot (\(reason)).")
            }
            reconcileDuplicateActiveRecords(keeping: nil, among: persistedActive)
            activeSession = nil
            stateMachine = SessionStateMachine(initialState: .idle)
            remainingSeconds = 0
            progress = 0
            recoveryNotice = "Recovered safely from corrupted session snapshot (\(reason)).\(clearFailureNote ?? "")"
            return .recoveredFromInvalidSnapshot(reason: reason)

        case let .validActive(snapshot):
            return recoverFromSnapshot(snapshot, isExpired: false, persistedActive: persistedActive)

        case let .expired(snapshot):
            return recoverFromSnapshot(snapshot, isExpired: true, persistedActive: persistedActive)

        case .none:
            guard let record = selectNewestValidRecord(from: persistedActive) else {
                reconcileDuplicateActiveRecords(keeping: nil, among: persistedActive)
                activeSession = nil
                if stateMachine.currentState.isLocked {
                    stateMachine = SessionStateMachine(initialState: .idle)
                }
                return .none
            }
            reconcileDuplicateActiveRecords(keeping: record.sessionID, among: persistedActive)
            return restoreOrExpireRecord(record, continuousSeconds: nil, bootSessionID: nil, extraNotice: nil)
        }
    }

    func handleSystemWillSleep() {
        guard let session = activeSession, stateMachine.currentState == .activeLocked else { return }
        persistCurrentSnapshotState(for: session)
    }

    func handleSystemDidWake() {
        recalculate(reason: "System did wake")
    }

    func handleAppDidBecomeActive() {
        recalculate(reason: "Application did become active")
    }

    func handleAppWillTerminate() {
        clockMonitor.stop()
        guard let session = activeSession, stateMachine.currentState == .activeLocked else { return }
        persistCurrentSnapshotState(for: session)
    }

    private func recoverFromSnapshot(
        _ snapshot: ActiveSessionSnapshot,
        isExpired: Bool,
        persistedActive: [StudySessionRecord]
    ) -> SessionRecoveryOutcome {
        do {
            if let existing = try persistenceService.fetchSession(id: snapshot.sessionID) {
                if existing.state == .unlocked && existing.endedAt != nil {
                    // Crash occurred after SwiftData marked completion but before snapshot file removal.
                    do {
                        try snapshotStore.clear()
                    } catch {
                        Self.logger.error("Failed to remove stale snapshot for completed session: \(error.localizedDescription, privacy: .public)")
                    }
                    reconcileDuplicateActiveRecords(keeping: existing.sessionID, among: persistedActive)
                    activeSession = nil
                    stateMachine = SessionStateMachine(initialState: .idle)
                    return .none
                }

                var didReconcileFields = false
                if existing.startedAt == nil {
                    existing.startedAt = snapshot.startedAt
                    didReconcileFields = true
                }
                if existing.scheduledEndAt == nil {
                    existing.scheduledEndAt = snapshot.plannedEndAt
                    didReconcileFields = true
                }
                if existing.durationSeconds <= 0 {
                    existing.durationSeconds = snapshot.durationSeconds
                    didReconcileFields = true
                }
                if didReconcileFields {
                    try persistenceService.save()
                }

                reconcileDuplicateActiveRecords(keeping: existing.sessionID, among: persistedActive)
                if isExpired {
                    return expireRecoveredRecord(existing)
                }
                return restoreActiveRecord(
                    existing,
                    continuousSeconds: snapshot.startedContinuousSeconds,
                    bootSessionID: snapshot.bootSessionID,
                    notice: nil
                )
            } else {
                // Crash recovery: reconstruct missing SwiftData record from validated snapshot.
                let reconstructed = StudySessionRecord(
                    sessionID: snapshot.sessionID,
                    name: snapshot.name,
                    goal: snapshot.goal,
                    durationSeconds: snapshot.durationSeconds,
                    strictness: snapshot.strictness,
                    state: .activeLocked,
                    startedAt: snapshot.startedAt,
                    scheduledEndAt: snapshot.plannedEndAt,
                    createdAt: snapshot.startedAt
                )
                try persistenceService.insert(reconstructed)
                try persistenceService.save()
                reconcileDuplicateActiveRecords(keeping: reconstructed.sessionID, among: persistedActive)

                if isExpired {
                    return expireRecoveredRecord(reconstructed)
                }
                return restoreActiveRecord(
                    reconstructed,
                    continuousSeconds: snapshot.startedContinuousSeconds,
                    bootSessionID: snapshot.bootSessionID,
                    notice: "Restored active session from recovery snapshot."
                )
            }
        } catch {
            let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
            lastError = mapped
            Self.logger.error("Snapshot recovery failed: \(mapped.localizedDescription, privacy: .public)")
            return .failed(mapped)
        }
    }

    private func restoreOrExpireRecord(
        _ record: StudySessionRecord,
        continuousSeconds: TimeInterval?,
        bootSessionID: String?,
        extraNotice: String?
    ) -> SessionRecoveryOutcome {
        guard let startedAt = record.startedAt, record.durationSeconds > 0 else {
            record.state = .unlocked
            record.endedAt = record.startedAt ?? record.createdAt
            record.endReason = record.startedAt == nil ? .cancelledBeforeStart : .recoveredExpired
            do {
                try persistenceService.save()
            } catch {
                Self.logger.error("Failed saving invalid record reconciliation: \(error.localizedDescription, privacy: .public)")
            }
            let reason = "Persisted session record was missing start timestamp."
            recoveryNotice = extraNotice ?? reason
            return .recoveredFromInvalidSnapshot(reason: reason)
        }

        let plannedEnd = record.scheduledEndAt ?? startedAt.addingTimeInterval(record.durationSeconds)
        record.scheduledEndAt = plannedEnd
        let eval = SessionTimingCalculator.evaluate(
            startedAt: startedAt,
            plannedEndAt: plannedEnd,
            durationSeconds: record.durationSeconds,
            startedContinuousSeconds: continuousSeconds,
            startedBootSessionID: bootSessionID,
            now: clock.now,
            nowContinuousSeconds: clock.continuousUptimeSeconds,
            nowBootSessionID: clock.bootSessionID
        )

        if eval.isExpired {
            return expireRecoveredRecord(record)
        }

        let snapshot = ActiveSessionSnapshot(
            sessionID: record.sessionID,
            name: record.name,
            goal: record.goal,
            durationSeconds: record.durationSeconds,
            strictness: record.strictness,
            state: .activeLocked,
            startedAt: startedAt,
            plannedEndAt: plannedEnd,
            lastPersistedAt: clock.now,
            startedContinuousSeconds: continuousSeconds ?? clock.continuousUptimeSeconds,
            bootSessionID: bootSessionID ?? clock.bootSessionID
        )
        do {
            try snapshotStore.save(snapshot)
        } catch {
            Self.logger.error("Failed to rewrite snapshot during record recovery: \(error.localizedDescription, privacy: .public)")
        }
        return restoreActiveRecord(
            record,
            continuousSeconds: snapshot.startedContinuousSeconds,
            bootSessionID: snapshot.bootSessionID,
            notice: extraNotice
        )
    }

    private func restoreActiveRecord(
        _ record: StudySessionRecord,
        continuousSeconds: TimeInterval?,
        bootSessionID: String?,
        notice: String?
    ) -> SessionRecoveryOutcome {
        record.state = .activeLocked
        activeSession = record
        lastCompletedSession = nil
        activeStartContinuousSeconds = continuousSeconds
        activeBootSessionID = bootSessionID
        stateMachine = SessionStateMachine(initialState: .activeLocked)
        recoveryNotice = notice

        let eval = updateTimingMetrics(for: record)
        if eval.isExpired {
            return expireRecoveredRecord(record)
        }
        startClock()
        return .restoredActive(sessionID: record.sessionID)
    }

    private func expireRecoveredRecord(_ record: StudySessionRecord) -> SessionRecoveryOutcome {
        activeSession = record
        stateMachine = SessionStateMachine(initialState: .activeLocked)
        do {
            _ = try completeActiveSession(reason: .recoveredExpired)
            recoveryNotice = "Session '\(record.name)' finished while StudyLock was closed and has been marked completed."
            return .completedExpired(sessionID: record.sessionID)
        } catch let engineError as SessionEngineError {
            lastError = engineError
            return .failed(engineError)
        } catch {
            let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
            lastError = mapped
            return .failed(mapped)
        }
    }

    private func selectNewestValidRecord(from records: [StudySessionRecord]) -> StudySessionRecord? {
        records
            .filter { $0.startedAt != nil && $0.durationSeconds > 0 }
            .sorted { ($0.startedAt ?? $0.createdAt) > ($1.startedAt ?? $1.createdAt) }
            .first
    }

    private func reconcileDuplicateActiveRecords(keeping keeperID: UUID?, among records: [StudySessionRecord]) {
        let duplicates = records.filter { $0.sessionID != keeperID && $0.state.isLocked && $0.endedAt == nil }
        guard !duplicates.isEmpty else { return }

        for duplicate in duplicates {
            duplicate.state = .unlocked
            if let started = duplicate.startedAt, duplicate.durationSeconds > 0 {
                let plannedEnd = duplicate.scheduledEndAt ?? started.addingTimeInterval(duplicate.durationSeconds)
                duplicate.endedAt = max(started, min(clock.now, plannedEnd))
                duplicate.endReason = .recoveredExpired
            } else {
                duplicate.endedAt = duplicate.createdAt
                duplicate.endReason = .cancelledBeforeStart
            }
        }
        do {
            try persistenceService.save()
        } catch {
            Self.logger.error("Failed saving duplicate active record reconciliation: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persistCurrentSnapshotState(for session: StudySessionRecord) {
        guard let startedAt = session.startedAt else { return }
        let plannedEnd = session.scheduledEndAt ?? startedAt.addingTimeInterval(session.durationSeconds)
        let snapshot = ActiveSessionSnapshot(
            sessionID: session.sessionID,
            name: session.name,
            goal: session.goal,
            durationSeconds: session.durationSeconds,
            strictness: session.strictness,
            state: session.state,
            startedAt: startedAt,
            plannedEndAt: plannedEnd,
            lastPersistedAt: clock.now,
            startedContinuousSeconds: activeStartContinuousSeconds,
            bootSessionID: activeBootSessionID
        )
        do {
            try snapshotStore.save(snapshot)
        } catch {
            Self.logger.error("Failed persisting snapshot during lifecycle event: \(error.localizedDescription, privacy: .public)")
        }
    }

    @discardableResult
    private func updateTimingMetrics(for session: StudySessionRecord) -> SessionTimingEvaluation {
        let startedAt = session.startedAt ?? clock.now
        let plannedEnd = session.scheduledEndAt ?? startedAt.addingTimeInterval(session.durationSeconds)
        let evaluation = SessionTimingCalculator.evaluate(
            startedAt: startedAt,
            plannedEndAt: plannedEnd,
            durationSeconds: session.durationSeconds,
            startedContinuousSeconds: activeStartContinuousSeconds,
            startedBootSessionID: activeBootSessionID,
            now: clock.now,
            nowContinuousSeconds: clock.continuousUptimeSeconds,
            nowBootSessionID: clock.bootSessionID
        )
        if remainingSeconds != evaluation.remainingSeconds {
            remainingSeconds = evaluation.remainingSeconds
        }
        if progress != evaluation.progress {
            progress = evaluation.progress
        }
        return evaluation
    }

    private func startClock() {
        clockMonitor.start(tickInterval: tickInterval) { [weak self] in
            self?.recalculate(reason: "Scheduled 1s tick")
        }
    }
}
