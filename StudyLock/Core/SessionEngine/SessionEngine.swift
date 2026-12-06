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
            case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart, .cancelledByUser:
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
            case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart, .cancelledByUser:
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

enum SessionIntegrityStatus: Equatable, Sendable {
    case notApplicable
    case verified
    case legacyUnsigned
    case failed(reason: String)

    var displayTitle: String {
        switch self {
        case .notApplicable: "Idle"
        case .verified: "Integrity Verified"
        case .legacyUnsigned: "Unsigned (Legacy)"
        case .failed: "Integrity Verification Failed"
        }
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
    private(set) var activeEnvironmentSnapshot: EnvironmentSnapshot?
    private(set) var lastCompletedSession: StudySessionRecord?
    private(set) var remainingSeconds: TimeInterval = 0
    private(set) var progress: Double = 0
    private(set) var nextAutoCompletionRetryAt: Date?
    private(set) var integrityStatus: SessionIntegrityStatus = .notApplicable
    private(set) var activeSessionGeneration: Int = 1
    var recoveryNotice: String?
    var lastError: SessionEngineError?
    var onSessionCompleted: (@MainActor (StudySessionRecord) -> Void)?

    private let persistenceService: any SessionPersistenceProviding
    private let snapshotStore: any ActiveSessionSnapshotStoring
    private let clock: any ClockSource
    private let clockMonitor: SessionClockMonitor
    private let tickInterval: Duration
    private let completionRetryCooldownSeconds: TimeInterval
    let restrictionEngine: RestrictionEngine?
    private let integrityService: SessionIntegrityService?
    private let guardianService: GuardianAuthorizationService?
    private let auditLog: SecurityAuditLog?
    private let watchdogService: (any WatchdogControlling)?

    private var activeStartContinuousSeconds: TimeInterval?
    private var activeBootSessionID: String?
    private var hasHandledTermination = false
    private var pendingUnlockReason: SessionEndReason?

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
        tickInterval: Duration = .seconds(1),
        completionRetryCooldownSeconds: TimeInterval = 15,
        restrictionEngine: RestrictionEngine? = nil,
        integrityService: SessionIntegrityService? = nil,
        guardianService: GuardianAuthorizationService? = nil,
        auditLog: SecurityAuditLog? = nil,
        watchdogService: (any WatchdogControlling)? = nil
    ) {
        self.persistenceService = persistenceService
        self.snapshotStore = snapshotStore
        self.clock = clock
        self.clockMonitor = clockMonitor
        self.tickInterval = tickInterval
        self.completionRetryCooldownSeconds = max(0, completionRetryCooldownSeconds)
        self.restrictionEngine = restrictionEngine
        self.integrityService = integrityService
        self.guardianService = guardianService
        self.auditLog = auditLog
        self.watchdogService = watchdogService
    }

    func clearLastError() {
        lastError = nil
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
        case .validActive, .expired, .integrityFailed:
            let error = SessionEngineError.conflictingActiveSession
            lastError = error
            throw error
        case .none, .invalid:
            break
        }

        guard !draft.hasScheduledStart else {
            let error = SessionEngineError.invalidConfiguration([
                "Scheduled future starts are not yet available. Disable scheduled start to begin immediately."
            ])
            lastError = error
            throw error
        }

        let startedAt = clock.now
        restrictionEngine?.refreshCapabilities()
        let capabilitySnapshot = restrictionEngine?.capabilityDescriptors ?? RestrictionCapabilityInspector.inspect(appGuardAuthorization: .notDetermined)
        let envSnapshot = EnvironmentSnapshot.capture(
            from: draft,
            capabilities: capabilitySnapshot,
            at: startedAt
        )
        let envSnapshotData: Data
        do {
            envSnapshotData = try envSnapshot.encodeJSON()
        } catch {
            let mapped = SessionEngineError.invalidConfiguration([error.localizedDescription])
            lastError = mapped
            throw mapped
        }

        let record: StudySessionRecord
        do {
            record = try StudySessionRecord.create(
                from: draft,
                durationSecondsOverride: durationSecondsOverride,
                state: .activeLocked,
                environmentSnapshotData: envSnapshotData,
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

        if let restrictionEngine {
            let outcome = restrictionEngine.activateRestrictions(for: envSnapshot, sessionID: record.sessionID)
            switch outcome {
            case .activated:
                break
            case let .awaitingAuthorization(reason):
                let mapped = SessionEngineError.restrictionAuthorizationRequired(reason)
                lastError = mapped
                throw mapped
            case let .failed(err):
                let mapped = SessionEngineError.restrictionActivationFailed(err.localizedDescription)
                lastError = mapped
                throw mapped
            }
        }

        let plannedEndAt = startedAt.addingTimeInterval(record.durationSeconds)
        let startedContinuous = clock.continuousUptimeSeconds
        let bootID = clock.bootSessionID
        let generation = 1

        record.startedAt = startedAt
        record.scheduledEndAt = plannedEndAt
        record.sessionGeneration = generation

        var signedManifest: SessionIntegrityManifest?
        var signedTag: String?
        if let integrityService {
            do {
                let signed = try integrityService.buildAndSignManifest(
                    sessionID: record.sessionID,
                    generation: generation,
                    startedAt: startedAt,
                    plannedEndAt: plannedEndAt,
                    durationSeconds: record.durationSeconds,
                    environmentSnapshotID: envSnapshot.snapshotID,
                    restrictionPolicy: envSnapshot.restrictionPolicy,
                    sessionState: .activeLocked
                )
                signedManifest = signed.manifest
                signedTag = signed.mac
                record.integrityTag = signed.mac
            } catch {
                if let restrictionEngine {
                    do {
                        try restrictionEngine.deactivateRestrictions(reason: .activationRollback)
                    } catch let rollbackError {
                        Self.logger.error("Failed rolling back restrictions after integrity signing error: \(rollbackError.localizedDescription, privacy: .public)")
                    }
                }
                let mapped = SessionEngineError.integrityVerificationFailed(error.localizedDescription)
                lastError = mapped
                throw mapped
            }
        }

        do {
            try persistenceService.insert(record)
            try persistenceService.save()
        } catch {
            if let restrictionEngine {
                do {
                    try restrictionEngine.deactivateRestrictions(reason: .activationRollback)
                } catch let rollbackError {
                    Self.logger.error("Failed rolling back restrictions after persistence error: \(rollbackError.localizedDescription, privacy: .public)")
                }
            }
            var cleanupDetail = ""
            do {
                try persistenceService.delete(record)
            } catch let cleanupError {
                Self.logger.error("Failed to clean up session record after save failure: \(cleanupError.localizedDescription, privacy: .public)")
                cleanupDetail = " (Cleanup also failed: \(cleanupError.localizedDescription))"
            }
            let mapped = SessionEngineError.persistenceFailed("\(error.localizedDescription)\(cleanupDetail)")
            lastError = mapped
            Self.logger.error("Session start persistence failed: \(mapped.localizedDescription, privacy: .public)")
            throw mapped
        }

        let snapshot = ActiveSessionSnapshot(
            sessionID: record.sessionID,
            sessionGeneration: generation,
            name: record.name,
            goal: record.goal,
            durationSeconds: record.durationSeconds,
            strictness: record.strictness,
            state: .activeLocked,
            startedAt: startedAt,
            plannedEndAt: plannedEndAt,
            lastPersistedAt: startedAt,
            startedContinuousSeconds: startedContinuous,
            bootSessionID: bootID,
            environmentSnapshot: envSnapshot,
            integrityManifest: signedManifest,
            integrityTag: signedTag
        )

        do {
            try snapshotStore.save(snapshot)
        } catch {
            if let restrictionEngine {
                do {
                    try restrictionEngine.deactivateRestrictions(reason: .activationRollback)
                } catch let rollbackError {
                    Self.logger.error("Failed rolling back restrictions after snapshot error: \(rollbackError.localizedDescription, privacy: .public)")
                }
            }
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
        activeEnvironmentSnapshot = envSnapshot
        activeSessionGeneration = generation
        integrityStatus = integrityService != nil ? .verified : .legacyUnsigned
        lastCompletedSession = nil
        activeStartContinuousSeconds = startedContinuous
        activeBootSessionID = bootID
        recoveryNotice = nil
        nextAutoCompletionRetryAt = nil
        hasHandledTermination = false
        pendingUnlockReason = nil

        watchdogService?.armForActiveSession()
        auditLog?.record(
            eventType: .sessionActivated,
            outcome: .success,
            sessionID: record.sessionID,
            safeContext: "Started session '\(record.name)' (\(Int(record.durationSeconds))s, policy: \(envSnapshot.restrictionPolicy.preset.rawValue))."
        )
        if integrityService != nil {
            auditLog?.record(
                eventType: .integrityVerificationSuccess,
                outcome: .success,
                sessionID: record.sessionID,
                safeContext: "Signed session integrity manifest v\(SessionIntegrityManifest.currentSchemaVersion)."
            )
        }

        updateTimingMetrics(for: record)
        startClock()
        return record
    }

    func recalculate(reason: String = "Clock tick", isPeriodicTick: Bool = false) {
        guard let session = activeSession, stateMachine.currentState == .activeLocked else {
            return
        }

        let evaluation = updateTimingMetrics(for: session)
        guard evaluation.isExpired else {
            return
        }

        if isPeriodicTick, let retryAt = nextAutoCompletionRetryAt, clock.now < retryAt {
            return
        }

        Self.logger.info("Active session expired (\(reason, privacy: .public)); completing session.")
        do {
            _ = try completeActiveSession(reason: .completedNormally)
        } catch let engineError as SessionEngineError {
            lastError = engineError
            nextAutoCompletionRetryAt = clock.now.addingTimeInterval(completionRetryCooldownSeconds)
        } catch {
            lastError = .persistenceFailed(error.localizedDescription)
            nextAutoCompletionRetryAt = clock.now.addingTimeInterval(completionRetryCooldownSeconds)
        }
    }

    @discardableResult
    func retryPendingCompletion() throws -> StudySessionRecord? {
        guard let session = activeSession else {
            return nil
        }
        let evaluation = updateTimingMetrics(for: session)
        guard evaluation.isExpired else {
            return nil
        }
        return try completeActiveSession(reason: .completedNormally)
    }

    @discardableResult
    func cancelActiveSession(guardianOutcome: GuardianAuthorizationOutcome? = nil) throws -> StudySessionRecord? {
        guard let session = activeSession else {
            return nil
        }
        if let policy = activeEnvironmentSnapshot?.restrictionPolicy, !policy.allowEarlyCancellation {
            let err = SessionEngineError.invalidStateTransition(
                "The active restriction policy does not permit early cancellation."
            )
            lastError = err
            throw err
        }
        if let guardianService, guardianService.isConfigured {
            guard let guardianOutcome, guardianOutcome.authorized else {
                auditLog?.record(
                    eventType: .authorizationAttempt,
                    outcome: .blocked,
                    sessionID: session.sessionID,
                    safeContext: "Early cancellation blocked without verified Guardian authorization."
                )
                let err = SessionEngineError.guardianAuthorizationRequired
                lastError = err
                throw err
            }
        }
        return try completeActiveSession(reason: .cancelledByUser)
    }

    func reengageUncertainRestrictions() {
        guard let session = activeSession else { return }
        let snapshot = activeEnvironmentSnapshot ?? resolveEnvironmentSnapshot(from: session, fallbackSnapshot: nil)
        restrictionEngine?.reconcileOnLaunch(
            hasActiveSession: true,
            activeSessionID: session.sessionID,
            recoveredSnapshot: snapshot,
            integrityVerified: true
        )
        if restrictionEngine?.currentState == .active {
            integrityStatus = integrityService != nil ? .verified : .legacyUnsigned
            persistCurrentSnapshotState(for: session)
            recoveryNotice = nil
            auditLog?.record(
                eventType: .sessionRecovered,
                outcome: .success,
                sessionID: session.sessionID,
                safeContext: "Re-engaged restrictions from uncertain recovery state."
            )
        }
    }

    func resetUncertainSession(guardianOutcome: GuardianAuthorizationOutcome? = nil) throws {
        guard activeSession != nil else {
            try retryPendingRestrictionCleanup()
            return
        }
        if let guardianService, guardianService.isConfigured {
            guard let guardianOutcome, guardianOutcome.authorized else {
                throw SessionEngineError.guardianAuthorizationRequired
            }
        }
        _ = try completeActiveSession(reason: .guardianUnlocked)
    }

    func retryPendingRestrictionCleanup() throws {
        guard let restrictionEngine else { return }
        Self.logger.info("[UnlockTrace] op=retryPendingRestrictionCleanup activeSession=\(self.activeSession?.sessionID.uuidString ?? "none", privacy: .public)")
        try restrictionEngine.deactivateRestrictions(reason: .recoveryCleanup)
        if case .restrictionDeactivationFailed = lastError {
            lastError = nil
        }
        recoveryNotice = nil
        if activeSession != nil, let pendingReason = pendingUnlockReason {
            _ = try completeActiveSession(reason: pendingReason)
        }
    }

    @discardableResult
    func completeActiveSession(reason: SessionEndReason = .completedNormally) throws -> StudySessionRecord? {
        guard let session = activeSession else {
            return nil
        }

        Self.logger.info("[UnlockTrace] sessionID=\(session.sessionID.uuidString, privacy: .public) op=completeActiveSessionStart reason=\(reason.rawValue, privacy: .public) sessionState=\(self.stateMachine.currentState.rawValue, privacy: .public) restrictionState=\(self.restrictionEngine?.currentState.rawValue ?? "none", privacy: .public)")

        if session.endedAt != nil && session.state == .unlocked {
            clockMonitor.stop()
            watchdogService?.disarm(reason: "Idempotent session completion (\(reason.rawValue))")
            var cleanupWarnings: [String] = []
            do {
                try snapshotStore.clear()
            } catch {
                Self.logger.error("Failed to clear snapshot during idempotent completion: \(error.localizedDescription, privacy: .public)")
                cleanupWarnings.append("Snapshot cleanup failed: \(error.localizedDescription)")
            }
            if let restrictionEngine {
                do {
                    try restrictionEngine.deactivateRestrictions(reason: deactivationReason(for: reason))
                } catch {
                    cleanupWarnings.append("Restriction cleanup failed: \(error.localizedDescription)")
                }
            }
            if !cleanupWarnings.isEmpty {
                recoveryNotice = "Session was already completed, but cleanup hit issues: \(cleanupWarnings.joined(separator: " "))"
            }
            activeSession = nil
            activeEnvironmentSnapshot = nil
            pendingUnlockReason = nil
            nextAutoCompletionRetryAt = nil
            return session
        }

        guard stateMachine.currentState == .activeLocked || stateMachine.currentState == .expired || stateMachine.currentState == .guardianAuth else {
            let error = SessionEngineError.invalidStateTransition(
                "Cannot complete session from state \(stateMachine.currentState.rawValue)."
            )
            lastError = error
            throw error
        }

        clockMonitor.stop()
        pendingUnlockReason = reason

        // Disarm Watchdog before deactivating so an app termination/crash mid-teardown never re-arms restrictions.
        watchdogService?.disarm(reason: "Session ending (\(reason.rawValue))")

        // Deactivate all restriction providers BEFORE marking the session unlocked in persistence, state machine, or UI.
        if let restrictionEngine {
            do {
                try restrictionEngine.deactivateRestrictions(reason: deactivationReason(for: reason))
                Self.logger.info("[UnlockTrace] sessionID=\(session.sessionID.uuidString, privacy: .public) op=restrictionDeactivation result=deactivated state=\(restrictionEngine.currentState.rawValue, privacy: .public)")
            } catch {
                let mapped = SessionEngineError.restrictionDeactivationFailed(error.localizedDescription)
                lastError = mapped
                recoveryNotice = "Restrictions did not deactivate cleanly (\(error.localizedDescription)). Session remains locked—use Retry Cleanup before launching restricted apps."
                Self.logger.error("[UnlockTrace] sessionID=\(session.sessionID.uuidString, privacy: .public) op=restrictionDeactivation result=failed error=\(error.localizedDescription, privacy: .public)")
                auditLog?.record(
                    eventType: .sessionInterrupted,
                    outcome: .failure,
                    sessionID: session.sessionID,
                    safeContext: "Unlock blocked because restriction deactivation failed: \(error.localizedDescription)"
                )
                throw mapped
            }
        }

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
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart, .cancelledByUser:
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
            let strayActive = try persistenceService.fetchActiveSessions()
            try reconcileDuplicateActiveRecords(keeping: session.sessionID, among: strayActive)
        } catch {
            session.endedAt = previousEndedAt
            session.state = previousState
            session.endReason = previousEndReason
            watchdogService?.armForActiveSession()
            nextAutoCompletionRetryAt = clock.now.addingTimeInterval(completionRetryCooldownSeconds)
            if previousState == .activeLocked {
                startClock()
            }
            let mapped = SessionEngineError.persistenceFailed(error.localizedDescription)
            lastError = mapped
            Self.logger.error("Session completion persistence failed: \(mapped.localizedDescription, privacy: .public)")
            throw mapped
        }

        var postCompletionWarnings: [String] = []
        do {
            try snapshotStore.clear()
        } catch {
            Self.logger.error("Snapshot cleanup failed after completion: \(error.localizedDescription, privacy: .public)")
            postCompletionWarnings.append("Snapshot cleanup failed: \(error.localizedDescription)")
        }

        do {
            if reason == .endedEarlyInDevelopment || reason == .guardianUnlocked || reason == .cancelledByUser {
                if stateMachine.currentState != .guardianAuth {
                    _ = try stateMachine.transition(to: .guardianAuth, reason: reason.displayTitle, at: clock.now)
                }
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

        lastError = nil
        if !postCompletionWarnings.isEmpty {
            recoveryNotice = "Session unlocked, but \(postCompletionWarnings.joined(separator: " "))"
        }
        nextAutoCompletionRetryAt = nil
        pendingUnlockReason = nil
        lastCompletedSession = session
        activeSession = nil
        activeEnvironmentSnapshot = nil
        integrityStatus = .notApplicable
        activeStartContinuousSeconds = nil
        activeBootSessionID = nil
        remainingSeconds = 0
        progress = reason == .completedNormally || reason == .recoveredExpired ? 1.0 : session.actualFocusedSeconds(asOf: completionTime) / max(1, session.durationSeconds)
        Self.logger.info("[UnlockTrace] sessionID=\(session.sessionID.uuidString, privacy: .public) op=sessionUnlocked newState=\(self.stateMachine.currentState.rawValue, privacy: .public) watchdogArmed=\(self.watchdogService?.status.isArmed ?? false, privacy: .public)")
        auditLog?.record(
            eventType: (reason == .completedNormally || reason == .recoveredExpired) ? .sessionCompleted : .sessionInterrupted,
            outcome: .success,
            sessionID: session.sessionID,
            safeContext: "Session ended cleanly with reason: \(reason.rawValue)."
        )
        onSessionCompleted?(session)
        return session
    }

    private func deactivationReason(for endReason: SessionEndReason) -> RestrictionDeactivationReason {
        switch endReason {
        case .completedNormally: .sessionCompleted
        case .recoveredExpired: .sessionExpired
        case .cancelledBeforeStart, .cancelledByUser, .endedEarlyInDevelopment, .guardianUnlocked: .sessionCancelled
        }
    }

    @discardableResult
    func recoverOnLaunch() -> SessionRecoveryOutcome {
        clockMonitor.stop()
        lastError = nil
        nextAutoCompletionRetryAt = nil
        hasHandledTermination = false
        integrityStatus = .notApplicable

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
        let hasPersistedLock: Bool
        switch snapshotResult {
        case .validActive, .expired, .integrityFailed:
            hasPersistedLock = true
        case .invalid, .none:
            hasPersistedLock = !persistedActive.isEmpty
        }
        let trippedLoopBreaker = watchdogService?.recordLaunchAndCheckLoopBreaker(hasPersistedLock: hasPersistedLock) ?? false

        switch snapshotResult {
        case let .integrityFailed(tamperedSnapshot, reason):
            integrityStatus = .failed(reason: reason)
            auditLog?.record(
                eventType: .integrityVerificationFailure,
                outcome: .failure,
                sessionID: tamperedSnapshot.sessionID,
                safeContext: "Snapshot integrity check failed: \(reason)"
            )
            do {
                if let fallbackRecord = persistedActive.first(where: { $0.sessionID == tamperedSnapshot.sessionID })
                    ?? selectNewestValidRecord(from: persistedActive) {
                    try reconcileDuplicateActiveRecords(keeping: fallbackRecord.sessionID, among: persistedActive)
                    return restoreOrExpireRecord(
                        fallbackRecord,
                        continuousSeconds: nil,
                        bootSessionID: nil,
                        extraNotice: "Session integrity verification failed (\(reason)). Restriction status is uncertain until verified.",
                        integrityVerified: false
                    )
                }
                try reconcileDuplicateActiveRecords(keeping: nil, among: persistedActive)
            } catch {
                let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
                lastError = mapped
                return .failed(mapped)
            }

            do {
                try snapshotStore.clear()
            } catch {
                Self.logger.error("Failed removing tampered orphan snapshot: \(error.localizedDescription, privacy: .public)")
            }
            activeSession = nil
            activeEnvironmentSnapshot = nil
            stateMachine = SessionStateMachine(initialState: .idle)
            remainingSeconds = 0
            progress = 0
            watchdogService?.disarm(reason: "Integrity-failed orphan snapshot cleared")
            restrictionEngine?.reconcileOnLaunch(hasActiveSession: false, activeSessionID: nil, recoveredSnapshot: nil, integrityVerified: false)
            recoveryNotice = "Detected modified or corrupted recovery snapshot (\(reason)). No active session was found in database."
            return .recoveredFromInvalidSnapshot(reason: reason)

        case let .invalid(reason):
            var clearFailureNote: String?
            do {
                try snapshotStore.clear()
            } catch {
                Self.logger.error("Failed clearing invalid snapshot: \(error.localizedDescription, privacy: .public)")
                clearFailureNote = " Failed to remove invalid snapshot file: \(error.localizedDescription)."
            }
            do {
                if let fallbackRecord = selectNewestValidRecord(from: persistedActive) {
                    try reconcileDuplicateActiveRecords(keeping: fallbackRecord.sessionID, among: persistedActive)
                    return restoreOrExpireRecord(
                        fallbackRecord,
                        continuousSeconds: nil,
                        bootSessionID: nil,
                        extraNotice: "Repaired invalid snapshot (\(reason)).\(clearFailureNote ?? "")",
                        integrityVerified: integrityService == nil
                    )
                }
                try reconcileDuplicateActiveRecords(keeping: nil, among: persistedActive)
            } catch {
                let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
                lastError = mapped
                Self.logger.error("Launch recovery failed reconciling active records after invalid snapshot: \(mapped.localizedDescription, privacy: .public)")
                return .failed(mapped)
            }
            activeSession = nil
            activeEnvironmentSnapshot = nil
            stateMachine = SessionStateMachine(initialState: .idle)
            remainingSeconds = 0
            progress = 0
            watchdogService?.disarm(reason: "Recovered from invalid snapshot without active session")
            restrictionEngine?.reconcileOnLaunch(hasActiveSession: false, activeSessionID: nil, recoveredSnapshot: nil)
            recoveryNotice = "Recovered safely from corrupted session snapshot (\(reason)).\(clearFailureNote ?? "")"
            return .recoveredFromInvalidSnapshot(reason: reason)

        case let .validActive(snapshot):
            let outcome = recoverFromSnapshot(snapshot, isExpired: false, persistedActive: persistedActive)
            if trippedLoopBreaker {
                let watchdogSuffix = (watchdogService?.status.isArmed == true)
                    ? "Rapid relaunch loop detected; force-quit protection remains armed."
                    : "Watchdog rapid-relaunch safety tripped and disarmed the watchdog."
                recoveryNotice = [recoveryNotice, watchdogSuffix].compactMap { $0 }.joined(separator: " ")
            }
            return outcome

        case let .expired(snapshot):
            return recoverFromSnapshot(snapshot, isExpired: true, persistedActive: persistedActive)

        case .none:
            do {
                guard let record = selectNewestValidRecord(from: persistedActive) else {
                    if let invalidRecord = persistedActive.first {
                        try reconcileDuplicateActiveRecords(keeping: invalidRecord.sessionID, among: persistedActive)
                        return restoreOrExpireRecord(invalidRecord, continuousSeconds: nil, bootSessionID: nil, extraNotice: nil)
                    }
                    activeSession = nil
                    activeEnvironmentSnapshot = nil
                    if stateMachine.currentState.isLocked {
                        stateMachine = SessionStateMachine(initialState: .idle)
                    }
                    watchdogService?.disarm(reason: "No active session on launch")
                    restrictionEngine?.reconcileOnLaunch(hasActiveSession: false, activeSessionID: nil, recoveredSnapshot: nil)
                    return .none
                }
                try reconcileDuplicateActiveRecords(keeping: record.sessionID, among: persistedActive)
                return restoreOrExpireRecord(
                    record,
                    continuousSeconds: nil,
                    bootSessionID: nil,
                    extraNotice: nil,
                    integrityVerified: integrityService == nil
                )
            } catch {
                let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
                lastError = mapped
                Self.logger.error("Launch recovery failed reconciling active records: \(mapped.localizedDescription, privacy: .public)")
                return .failed(mapped)
            }
        }
    }

    func handleSystemWillSleep() {
        guard let session = activeSession, stateMachine.currentState == .activeLocked else { return }
        persistCurrentSnapshotState(for: session)
    }

    func handleSystemDidWake() {
        recalculate(reason: "System did wake", isPeriodicTick: false)
    }

    func handleAppDidBecomeActive() {
        recalculate(reason: "Application did become active", isPeriodicTick: false)
        restrictionEngine?.handleAppDidBecomeActive()
    }

    func handleAppWillResignActive() {
        restrictionEngine?.handleAppWillResignActive()
    }

    func handleAppWillTerminate() {
        guard !hasHandledTermination else { return }
        hasHandledTermination = true
        clockMonitor.stop()
        // Normal NSApplication termination (logout/restart/authorized quit) disarms Watchdog so OS shutdown isn't blocked;
        // unexpected crashes or kill -9 skip willTerminate and leave Watchdog armed.
        watchdogService?.disarm(reason: "Normal application termination")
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
                    var clearFailureMessage: String?
                    do {
                        try snapshotStore.clear()
                    } catch {
                        Self.logger.error("Failed to remove stale snapshot for completed session: \(error.localizedDescription, privacy: .public)")
                        clearFailureMessage = "Completed session had a stale snapshot file that could not be removed: \(error.localizedDescription)"
                    }
                    try reconcileDuplicateActiveRecords(keeping: existing.sessionID, among: persistedActive)
                    watchdogService?.disarm(reason: "Cleared stale snapshot for already-unlocked session")
                    activeSession = nil
                    activeEnvironmentSnapshot = nil
                    stateMachine = SessionStateMachine(initialState: .idle)
                    restrictionEngine?.reconcileOnLaunch(hasActiveSession: false, activeSessionID: nil, recoveredSnapshot: nil)
                    if let clearFailureMessage {
                        recoveryNotice = clearFailureMessage
                        lastError = .snapshotFailed(clearFailureMessage)
                    }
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
                if existing.environmentSnapshotData == nil, let envSnap = snapshot.environmentSnapshot {
                    do {
                        existing.environmentSnapshotData = try envSnap.encodeJSON()
                        didReconcileFields = true
                    } catch {
                        Self.logger.error("Failed encoding snapshot during record field reconciliation: \(error.localizedDescription, privacy: .public)")
                    }
                }
                if didReconcileFields {
                    try persistenceService.save()
                }

                let resolvedEnvSnapshot = resolveEnvironmentSnapshot(from: existing, fallbackSnapshot: snapshot.environmentSnapshot)
                try reconcileDuplicateActiveRecords(keeping: existing.sessionID, among: persistedActive)

                var integrityVerified = true
                var integrityNotice: String?
                if let integrityService {
                    let check = integrityService.verifySessionConsistency(
                        record: existing,
                        snapshot: snapshot,
                        environmentSnapshot: resolvedEnvSnapshot
                    )
                    if check.isVerified {
                        integrityStatus = .verified
                        auditLog?.record(
                            eventType: .integrityVerificationSuccess,
                            outcome: .success,
                            sessionID: existing.sessionID,
                            safeContext: "Verified recovered session snapshot and SwiftData record."
                        )
                    } else if case .missingIntegrityData = check, snapshot.schemaVersion < 3 {
                        integrityStatus = .legacyUnsigned
                    } else {
                        integrityVerified = false
                        let reason = check.failureReason ?? "Session consistency check failed."
                        integrityStatus = .failed(reason: reason)
                        integrityNotice = "Session integrity warning: \(reason)"
                        auditLog?.record(
                            eventType: .integrityVerificationFailure,
                            outcome: .failure,
                            sessionID: existing.sessionID,
                            safeContext: reason
                        )
                    }
                } else {
                    integrityStatus = .legacyUnsigned
                }

                if isExpired {
                    return expireRecoveredRecord(existing)
                }
                return restoreActiveRecord(
                    existing,
                    environmentSnapshot: resolvedEnvSnapshot,
                    continuousSeconds: snapshot.startedContinuousSeconds,
                    bootSessionID: snapshot.bootSessionID,
                    notice: integrityNotice,
                    integrityVerified: integrityVerified
                )
            } else {
                // Crash recovery: reconstruct missing SwiftData record from validated snapshot.
                let encodedEnvData: Data?
                if let envSnap = snapshot.environmentSnapshot {
                    do {
                        encodedEnvData = try envSnap.encodeJSON()
                    } catch {
                        Self.logger.error("Failed encoding environment snapshot during crash record reconstruction: \(error.localizedDescription, privacy: .public)")
                        encodedEnvData = nil
                    }
                } else {
                    encodedEnvData = nil
                }

                let reconstructed = StudySessionRecord(
                    sessionID: snapshot.sessionID,
                    name: snapshot.name,
                    goal: snapshot.goal,
                    environmentID: snapshot.environmentSnapshot?.environmentID,
                    durationSeconds: snapshot.durationSeconds,
                    strictness: snapshot.strictness,
                    state: .activeLocked,
                    startedAt: snapshot.startedAt,
                    scheduledEndAt: snapshot.plannedEndAt,
                    allowedApplications: snapshot.environmentSnapshot?.allowedApplications ?? [],
                    allowedWebsites: snapshot.environmentSnapshot?.allowedWebsites ?? [],
                    environmentSnapshotData: encodedEnvData,
                    createdAt: snapshot.startedAt
                )
                try persistenceService.insert(reconstructed)
                try persistenceService.save()
                try reconcileDuplicateActiveRecords(keeping: reconstructed.sessionID, among: persistedActive)

                if isExpired {
                    return expireRecoveredRecord(reconstructed)
                }
                return restoreActiveRecord(
                    reconstructed,
                    environmentSnapshot: snapshot.environmentSnapshot,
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
        extraNotice: String?,
        integrityVerified: Bool = true
    ) -> SessionRecoveryOutcome {
        guard let startedAt = record.startedAt, record.durationSeconds > 0 else {
            let previousState = record.state
            let previousEndedAt = record.endedAt
            let previousEndReason = record.endReason
            record.state = .unlocked
            record.endedAt = record.startedAt ?? record.createdAt
            record.endReason = record.startedAt == nil ? .cancelledBeforeStart : .recoveredExpired
            do {
                try persistenceService.save()
            } catch {
                record.state = previousState
                record.endedAt = previousEndedAt
                record.endReason = previousEndReason
                let mapped = SessionEngineError.recoveryFailed(error.localizedDescription)
                lastError = mapped
                Self.logger.error("Failed saving invalid record reconciliation: \(error.localizedDescription, privacy: .public)")
                return .failed(mapped)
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

        let anchoredContinuousSeconds = continuousSeconds ?? clock.continuousUptimeSeconds.map { $0 - eval.elapsedSeconds }
        let anchoredBootID = bootSessionID ?? clock.bootSessionID
        let resolvedEnvSnapshot = resolveEnvironmentSnapshot(from: record, fallbackSnapshot: nil)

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
            startedContinuousSeconds: anchoredContinuousSeconds,
            bootSessionID: anchoredBootID,
            environmentSnapshot: resolvedEnvSnapshot
        )
        var snapshotWarning: String?
        do {
            try snapshotStore.save(snapshot)
        } catch {
            Self.logger.error("Failed to rewrite snapshot during record recovery: \(error.localizedDescription, privacy: .public)")
            lastError = .snapshotFailed(error.localizedDescription)
            snapshotWarning = "Recovered active session, but failed to update recovery snapshot: \(error.localizedDescription)"
        }
        let combinedNotice = [extraNotice, snapshotWarning].compactMap { $0 }.joined(separator: " ")
        return restoreActiveRecord(
            record,
            environmentSnapshot: resolvedEnvSnapshot,
            continuousSeconds: snapshot.startedContinuousSeconds,
            bootSessionID: snapshot.bootSessionID,
            notice: combinedNotice.isEmpty ? nil : combinedNotice,
            integrityVerified: integrityVerified
        )
    }

    private func restoreActiveRecord(
        _ record: StudySessionRecord,
        environmentSnapshot: EnvironmentSnapshot?,
        continuousSeconds: TimeInterval?,
        bootSessionID: String?,
        notice: String?,
        integrityVerified: Bool = true
    ) -> SessionRecoveryOutcome {
        record.state = .activeLocked
        activeSession = record
        activeEnvironmentSnapshot = environmentSnapshot
        activeSessionGeneration = record.sessionGeneration ?? 1
        if integrityService == nil {
            integrityStatus = .legacyUnsigned
        } else if !integrityVerified, case .notApplicable = integrityStatus {
            integrityStatus = .failed(reason: "Integrity verification failed during recovery.")
        }
        lastCompletedSession = nil
        activeStartContinuousSeconds = continuousSeconds
        activeBootSessionID = bootSessionID
        stateMachine = SessionStateMachine(initialState: .activeLocked)
        recoveryNotice = notice

        let eval = updateTimingMetrics(for: record)
        if eval.isExpired {
            return expireRecoveredRecord(record)
        }
        watchdogService?.armForActiveSession()
        auditLog?.record(
            eventType: .sessionRecovered,
            outcome: integrityVerified ? .success : .warning,
            sessionID: record.sessionID,
            safeContext: integrityVerified ? "Recovered active session cleanly." : "Recovered active session with unverified integrity."
        )
        restrictionEngine?.reconcileOnLaunch(
            hasActiveSession: true,
            activeSessionID: record.sessionID,
            recoveredSnapshot: environmentSnapshot,
            integrityVerified: integrityVerified
        )
        startClock()
        return .restoredActive(sessionID: record.sessionID)
    }

    private func expireRecoveredRecord(_ record: StudySessionRecord) -> SessionRecoveryOutcome {
        record.state = .activeLocked
        activeSession = record
        stateMachine = SessionStateMachine(initialState: .activeLocked)
        updateTimingMetrics(for: record)
        do {
            _ = try completeActiveSession(reason: .recoveredExpired)
            restrictionEngine?.reconcileOnLaunch(hasActiveSession: false, activeSessionID: nil, recoveredSnapshot: nil)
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

    private func resolveEnvironmentSnapshot(
        from record: StudySessionRecord,
        fallbackSnapshot: EnvironmentSnapshot?
    ) -> EnvironmentSnapshot? {
        if let fallbackSnapshot {
            return fallbackSnapshot
        }
        if let data = record.environmentSnapshotData {
            do {
                return try EnvironmentSnapshot.decodeJSON(data)
            } catch {
                Self.logger.error("Failed decoding persisted EnvironmentSnapshot on session record \(record.sessionID.uuidString, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return nil
    }

    private func selectNewestValidRecord(from records: [StudySessionRecord]) -> StudySessionRecord? {
        records
            .filter { $0.startedAt != nil && $0.durationSeconds > 0 }
            .sorted { ($0.startedAt ?? $0.createdAt) > ($1.startedAt ?? $1.createdAt) }
            .first
    }

    private func reconcileDuplicateActiveRecords(keeping keeperID: UUID?, among records: [StudySessionRecord]) throws {
        let duplicates = records.filter { $0.sessionID != keeperID && $0.state.isLocked && $0.endedAt == nil }
        guard !duplicates.isEmpty else { return }

        let previousStates = duplicates.map { ($0, $0.state, $0.endedAt, $0.endReason) }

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
            for (record, prevState, prevEndedAt, prevReason) in previousStates {
                record.state = prevState
                record.endedAt = prevEndedAt
                record.endReason = prevReason
            }
            Self.logger.error("Failed saving duplicate active record reconciliation: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    private func persistCurrentSnapshotState(for session: StudySessionRecord) {
        guard let startedAt = session.startedAt else { return }
        let plannedEnd = session.scheduledEndAt ?? startedAt.addingTimeInterval(session.durationSeconds)

        var manifest: SessionIntegrityManifest?
        var mac: String?
        if let integrityService {
            let policy = activeEnvironmentSnapshot?.restrictionPolicy ?? RestrictionPolicy.fromStrictness(session.strictness)
            do {
                let signed = try integrityService.buildAndSignManifest(
                    sessionID: session.sessionID,
                    generation: activeSessionGeneration,
                    startedAt: startedAt,
                    plannedEndAt: plannedEnd,
                    durationSeconds: session.durationSeconds,
                    environmentSnapshotID: activeEnvironmentSnapshot?.snapshotID,
                    restrictionPolicy: policy,
                    sessionState: session.state
                )
                manifest = signed.manifest
                mac = signed.mac
            } catch {
                Self.logger.error("Failed signing snapshot during lifecycle event: \(error.localizedDescription, privacy: .public)")
            }
        }

        let snapshot = ActiveSessionSnapshot(
            sessionID: session.sessionID,
            sessionGeneration: activeSessionGeneration,
            name: session.name,
            goal: session.goal,
            durationSeconds: session.durationSeconds,
            strictness: session.strictness,
            state: session.state,
            startedAt: startedAt,
            plannedEndAt: plannedEnd,
            lastPersistedAt: clock.now,
            startedContinuousSeconds: activeStartContinuousSeconds,
            bootSessionID: activeBootSessionID,
            environmentSnapshot: activeEnvironmentSnapshot,
            integrityManifest: manifest,
            integrityTag: mac
        )
        do {
            try snapshotStore.save(snapshot)
        } catch {
            Self.logger.error("Failed persisting snapshot during lifecycle event: \(error.localizedDescription, privacy: .public)")
            lastError = .snapshotFailed(error.localizedDescription)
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
            self?.recalculate(reason: "Scheduled 1s tick", isPeriodicTick: true)
        }
    }
}
