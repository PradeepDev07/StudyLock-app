import Foundation
import Observation
import os

enum RestrictionStatusTone: String, Equatable, Sendable {
    case unrestricted
    case configuredOnly
    case authorizationRequired
    case browserOnly
    case partial
    case active
    case unsupported
    case uncertain
    case recoveryRequired
    case deactivationFailed
    case failed
}

struct RestrictionStatusSummary: Equatable, Sendable {
    let tone: RestrictionStatusTone
    let headline: String
    let detail: String
    let activeMechanisms: [String]
    let unavailableMechanisms: [String]
}

enum RestrictionDeactivationReason: String, Sendable {
    case sessionCompleted
    case sessionCancelled
    case sessionExpired
    case activationRollback
    case authorizationRevoked
    case recoveryCleanup
}

enum RestrictionEngineError: Error, Equatable, LocalizedError, Sendable {
    case authorizationRequired(String)
    case activationFailed(String)
    case deactivationFailed(String)
    case recoveryRequired(String)
    case concurrentOperationInProgress

    var errorDescription: String? {
        switch self {
        case let .authorizationRequired(detail):
            detail
        case let .activationFailed(detail):
            "Restriction activation failed: \(detail)"
        case let .deactivationFailed(detail):
            "Failed to cleanly deactivate restrictions: \(detail)"
        case let .recoveryRequired(detail):
            "Restriction recovery required: \(detail)"
        case .concurrentOperationInProgress:
            "A restriction operation is already in progress."
        }
    }
}

enum RestrictionActivationOutcome: Equatable, Sendable {
    case activated(RestrictionStatusSummary)
    case awaitingAuthorization(reason: String)
    case failed(RestrictionEngineError)
}

/// Coordinates capability inspection, authorization, restriction state machine,
/// real macOS providers, and crash-recovery reconciliation.
@MainActor
@Observable
final class RestrictionEngine {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "RestrictionEngine")

    private(set) var stateMachine = RestrictionStateMachine(initialState: .inactive)
    private(set) var activeSnapshot: EnvironmentSnapshot?
    private(set) var capabilityDescriptors: [RestrictionCapabilityDescriptor] = []
    private(set) var blockedAppEvents: [BlockedAppEvent] = []
    private(set) var lastError: RestrictionEngineError?
    private(set) var recoveryNotice: String?

    let authorizationManager: RestrictionAuthorizationManager
    let browserController: BrowserController
    let browserProvider: BrowserRestrictionProvider
    let appRestrictionProvider: MacOSAppRestrictionProvider?

    private let additionalProviders: [any RestrictionProvider]
    private let recoveryStore: any RestrictionRecoveryStoring
    private let probe: RuntimeEnvironmentProbe
    private let auditLog: SecurityAuditLog?
    private var isOperationInProgress = false
    private var activeSessionID: UUID?

    init(
        authorizationManager: RestrictionAuthorizationManager = RestrictionAuthorizationManager(),
        browserController: BrowserController = BrowserController(),
        appRestrictionProvider: MacOSAppRestrictionProvider? = MacOSAppRestrictionProvider(),
        additionalProviders: [any RestrictionProvider] = [],
        recoveryStore: any RestrictionRecoveryStoring = RestrictionRecoveryStore(),
        probe: RuntimeEnvironmentProbe = .current(),
        auditLog: SecurityAuditLog? = nil
    ) {
        self.authorizationManager = authorizationManager
        self.browserController = browserController
        self.browserProvider = BrowserRestrictionProvider(browserController: browserController)
        self.appRestrictionProvider = appRestrictionProvider
        self.additionalProviders = additionalProviders
        self.recoveryStore = recoveryStore
        self.probe = probe
        self.auditLog = auditLog

        appRestrictionProvider?.onBlockedAppEvent = { [weak self] event in
            self?.recordBlockedAppEvent(event)
        }
        authorizationManager.onAuthorizationRevoked = { [weak self] in
            self?.handleAuthorizationRevoked()
        }
        refreshCapabilities()
    }

    var currentState: RestrictionLifecycleState {
        stateMachine.currentState
    }

    var isActive: Bool {
        stateMachine.currentState == .active
    }

    var statusSummary: RestrictionStatusSummary {
        buildStatusSummary(for: activeSnapshot?.restrictionPolicy)
    }

    func clearErrors() {
        lastError = nil
        recoveryNotice = nil
    }

    func refreshCapabilities() {
        capabilityDescriptors = RestrictionCapabilityInspector.inspect(
            probe: probe,
            appGuardAuthorization: authorizationManager.appGuardAuthorization,
            isBrowserActive: browserProvider.isActive,
            isAppGuardActive: appRestrictionProvider?.isActive ?? false,
            isKioskActive: appRestrictionProvider?.isKioskPresentationEngaged ?? false,
            hasValidSnapshot: stateMachine.currentState != .recoveryRequired
                && stateMachine.currentState != .deactivationFailed
                && stateMachine.currentState != .uncertain
        )
    }

    func statusSummary(for policy: RestrictionPolicy?) -> RestrictionStatusSummary {
        buildStatusSummary(for: policy)
    }

    /// Validates capabilities and authorization, then transactionally activates enabled providers.
    @discardableResult
    func activateRestrictions(
        for snapshot: EnvironmentSnapshot,
        sessionID: UUID
    ) -> RestrictionActivationOutcome {
        guard !isOperationInProgress else {
            let err = RestrictionEngineError.concurrentOperationInProgress
            lastError = err
            return .failed(err)
        }
        guard stateMachine.currentState == .inactive || stateMachine.currentState == .failed || stateMachine.currentState == .uncertain else {
            let err = RestrictionEngineError.activationFailed("Restrictions are currently \(stateMachine.currentState.displayTitle).")
            lastError = err
            return .failed(err)
        }

        isOperationInProgress = true
        defer {
            isOperationInProgress = false
            refreshCapabilities()
        }

        lastError = nil
        do {
            _ = try stateMachine.transition(to: .preparing, reason: "Preparing restrictions for '\(snapshot.environmentName)'")
        } catch {
            let err = RestrictionEngineError.activationFailed(error.localizedDescription)
            lastError = err
            return .failed(err)
        }

        let policy = snapshot.restrictionPolicy

        if !policy.hasAnyRestrictionEnabled {
            activeSnapshot = snapshot
            do {
                _ = try stateMachine.transition(to: .activating, reason: "Unrestricted session policy")
                _ = try stateMachine.transition(to: .active, reason: "Session running without active restrictions")
                try persistState(sessionID: sessionID, snapshot: snapshot, activeProviderIDs: [])
                activeSessionID = sessionID
                browserProvider.applySessionSnapshot(snapshot)
                return .activated(buildStatusSummary(for: policy))
            } catch {
                stateMachine = RestrictionStateMachine(initialState: .failed)
                activeSnapshot = nil
                let err = RestrictionEngineError.activationFailed(error.localizedDescription)
                lastError = err
                return .failed(err)
            }
        }

        // Check authorization when App Guard or external browser blocking is requested.
        if policy.enforceAppGuard || policy.blockExternalBrowsers {
            if probe.isSandboxed {
                transitionSafely(to: .failed, reason: "App Sandbox blocks NSWorkspace App Guard")
                let err = RestrictionEngineError.activationFailed("App Guard requires an unsandboxed macOS build.")
                lastError = err
                return .failed(err)
            }

            if authorizationManager.appGuardAuthorization != .authorized {
                transitionSafely(to: .awaitingAuthorization, reason: "App Guard authorization required")
                _ = authorizationManager.beginAuthorizationRequestIfNeeded(for: policy)
                transitionSafely(to: .inactive, reason: "Waiting for App Guard authorization")
                let reason = authorizationManager.appGuardAuthorization == .denied || authorizationManager.appGuardAuthorization == .revoked
                    ? "App Guard permission is currently \(authorizationManager.appGuardAuthorization.displayTitle.lowercased()). Authorize App Guard or choose Browser-Focused Study."
                    : "Authorize App Guard before starting a session with application restrictions."
                lastError = .authorizationRequired(reason)
                return .awaitingAuthorization(reason: reason)
            }
        }

        do {
            _ = try stateMachine.transition(to: .activating, reason: "Activating supported macOS providers")
        } catch {
            let err = RestrictionEngineError.activationFailed(error.localizedDescription)
            lastError = err
            return .failed(err)
        }

        var activatedProviders: [any RestrictionProvider] = []
        var activatedIDs: [String] = []
        var recoveryStatePersisted = false
        let candidateProviders = allProviders().filter { $0.isApplicable(for: policy) }

        do {
            try persistState(
                sessionID: sessionID,
                snapshot: snapshot,
                activeProviderIDs: candidateProviders.map(\.providerID)
            )
            recoveryStatePersisted = true
            for provider in candidateProviders {
                activatedProviders.append(provider)
                let result = try provider.activate(using: snapshot)
                guard result.isActive, case .active = provider.healthStatus() else {
                    throw RestrictionEngineError.activationFailed("Provider '\(provider.providerID)' did not verify active status.")
                }
                activatedIDs.append(result.providerID)
            }

            try persistState(sessionID: sessionID, snapshot: snapshot, activeProviderIDs: activatedIDs)
            _ = try stateMachine.transition(to: .active, reason: "Supported restrictions active")
            activeSnapshot = snapshot
            activeSessionID = sessionID
            browserProvider.applySessionSnapshot(snapshot)
            blockedAppEvents = []
            return .activated(buildStatusSummary(for: policy))
        } catch {
            Self.logger.error("Restriction activation failed; rolling back \(activatedProviders.count) provider(s): \(error.localizedDescription, privacy: .public)")
            auditLog?.record(
                eventType: .restrictionActivationFailure,
                outcome: .failure,
                sessionID: sessionID,
                safeContext: error.localizedDescription
            )
            var rollbackFailures: [String] = []
            for provider in activatedProviders.reversed() {
                do {
                    try provider.deactivate()
                } catch let rollbackError {
                    Self.logger.error("Rollback deactivation failed for \(provider.providerID, privacy: .public): \(rollbackError.localizedDescription, privacy: .public)")
                    rollbackFailures.append("\(provider.providerID): \(rollbackError.localizedDescription)")
                }
            }
            if recoveryStatePersisted && rollbackFailures.isEmpty && !hasAnyResidualEnforcementState() {
                do {
                    try recoveryStore.clear()
                } catch let clearError {
                    Self.logger.error("Failed clearing restriction recovery store during rollback: \(clearError.localizedDescription, privacy: .public)")
                    rollbackFailures.append("Recovery store cleanup: \(clearError.localizedDescription)")
                }
            }

            let residualEnforcementRemains = hasAnyResidualEnforcementState()
            if !rollbackFailures.isEmpty || residualEnforcementRemains {
                if residualEnforcementRemains {
                    rollbackFailures.append("Residual enforcement remains after activation rollback.")
                }
                activeSnapshot = snapshot
                activeSessionID = sessionID
                let detail = rollbackFailures.joined(separator: "; ")
                transitionSafely(to: .deactivationFailed, reason: detail)
                lastError = .deactivationFailed(detail)
                return .failed(.activationFailed("\(error.localizedDescription) Cleanup requires retry: \(detail)"))
            }

            activeSnapshot = nil
            activeSessionID = nil
            do {
                _ = try stateMachine.transition(to: .failed, reason: "Provider activation failed")
            } catch {
                stateMachine = RestrictionStateMachine(initialState: .failed)
            }
            let mapped = RestrictionEngineError.activationFailed(error.localizedDescription)
            lastError = mapped
            return .failed(mapped)
        }
    }

    /// Idempotently deactivates all active restriction providers and restores the user's environment.
    func deactivateRestrictions(reason: RestrictionDeactivationReason) throws {
        guard !isOperationInProgress else {
            throw RestrictionEngineError.concurrentOperationInProgress
        }

        let previousState = stateMachine.currentState
        if previousState == .inactive && !hasAnyResidualEnforcementState() {
            do {
                try recoveryStore.clear()
            } catch {
                let detail = "Recovery store cleanup failed: \(error.localizedDescription)"
                transitionSafely(to: .deactivationFailed, reason: detail)
                let mapped = RestrictionEngineError.deactivationFailed(detail)
                lastError = mapped
                throw mapped
            }
            activeSnapshot = nil
            activeSessionID = nil
            refreshCapabilities()
            return
        }

        isOperationInProgress = true
        defer {
            isOperationInProgress = false
            refreshCapabilities()
        }

        Self.logger.info("[UnlockTrace] op=deactivateStart prevState=\(previousState.rawValue, privacy: .public) reason=\(reason.rawValue, privacy: .public)")

        do {
            try persistDeactivationState()
        } catch {
            let detail = "Failed to persist restriction recovery state before cleanup: \(error.localizedDescription)"
            transitionSafely(to: .deactivationFailed, reason: detail)
            let mapped = RestrictionEngineError.deactivationFailed(detail)
            lastError = mapped
            throw mapped
        }

        if stateMachine.canTransition(to: .deactivating) {
            transitionSafely(to: .deactivating, reason: "Deactivating (\(reason.rawValue))")
        }

        var failures: [String] = []
        for provider in allProviders().reversed() {
            do {
                try provider.deactivate()
                let residual = provider.hasResidualEnforcementState
                Self.logger.info("[UnlockTrace] op=providerDeactivate provider=\(provider.providerID, privacy: .public) result=ok residual=\(residual, privacy: .public)")
                if residual {
                    let details = provider.residualEnforcementDetails
                    let message = details.isEmpty
                        ? "residual enforcement remained active after deactivate."
                        : details.joined(separator: " ")
                    failures.append("\(provider.providerID): \(message)")
                }
            } catch {
                Self.logger.error("[UnlockTrace] op=providerDeactivate provider=\(provider.providerID, privacy: .public) result=error detail=\(error.localizedDescription, privacy: .public)")
                let details = provider.residualEnforcementDetails
                let residual = details.isEmpty ? "" : " Remaining enforcement: \(details.joined(separator: " "))"
                failures.append("\(provider.providerID): \(error.localizedDescription)\(residual)")
            }
        }

        if failures.isEmpty, hasAnyResidualEnforcementState() {
            failures.append("Global restriction verification failed: residual enforcement remains active.")
        }

        if failures.isEmpty {
            do {
                try recoveryStore.clear()
            } catch {
                Self.logger.error("[UnlockTrace] op=recoveryStoreClear result=error detail=\(error.localizedDescription, privacy: .public)")
                failures.append("Recovery store cleanup: \(error.localizedDescription)")
            }
        }

        if failures.isEmpty {
            activeSnapshot = nil
            activeSessionID = nil
            transitionSafely(to: .inactive, reason: "Restrictions restored (\(reason.rawValue))")
            lastError = nil
            Self.logger.info("[UnlockTrace] op=deactivateComplete prevState=\(previousState.rawValue, privacy: .public) newState=\(self.stateMachine.currentState.rawValue, privacy: .public) result=deactivated")
            auditLog?.record(
                eventType: .restrictionDeactivated,
                outcome: .success,
                safeContext: "Restrictions deactivated (\(reason.rawValue))."
            )
            return
        }

        let detail = failures.isEmpty
            ? "Residual restriction enforcement remained active after deactivation attempt."
            : failures.joined(separator: "; ")
        transitionSafely(to: .deactivationFailed, reason: detail)
        let mapped = RestrictionEngineError.deactivationFailed(detail)
        lastError = mapped
        Self.logger.error("[UnlockTrace] op=deactivateComplete prevState=\(previousState.rawValue, privacy: .public) newState=\(self.stateMachine.currentState.rawValue, privacy: .public) result=failed error=\(detail, privacy: .public)")
        auditLog?.record(
            eventType: .restrictionDeactivated,
            outcome: .failure,
            safeContext: detail
        )
        throw mapped
    }

    private func transitionSafely(to nextState: RestrictionLifecycleState, reason: String) {
        if stateMachine.canTransition(to: nextState) {
            do {
                _ = try stateMachine.transition(to: nextState, reason: reason)
                return
            } catch {
                Self.logger.error("Restriction state transition error: \(error.localizedDescription, privacy: .public)")
            }
        }
        stateMachine = RestrictionStateMachine(initialState: nextState)
    }

    func handleAuthorizationRevoked() {
        refreshCapabilities()
        guard stateMachine.currentState == .active || hasAnyActiveProvider() else { return }

        Self.logger.warning("App Guard authorization revoked while session active; deactivating App Guard provider.")
        do {
            try appRestrictionProvider?.deactivate()
            recoveryNotice = "App Guard permission was revoked. External application restrictions were deactivated; StudyLock's built-in browser remains active if configured."
            if let snapshot = activeSnapshot {
                let updatedPolicy = RestrictionPolicy(
                    preset: .custom,
                    enforceBrowserAllowlist: snapshot.restrictionPolicy.enforceBrowserAllowlist,
                    enforceAppGuard: false,
                    blockExternalBrowsers: false,
                    enableForegroundKioskOptions: false,
                    allowEarlyCancellation: snapshot.restrictionPolicy.allowEarlyCancellation
                )
                let updatedSnapshot = EnvironmentSnapshot(
                    snapshotID: snapshot.snapshotID,
                    environmentID: snapshot.environmentID,
                    environmentName: snapshot.environmentName,
                    environmentSummary: snapshot.environmentSummary,
                    allowedApplications: snapshot.allowedApplications,
                    allowedWebsites: snapshot.allowedWebsites,
                    restrictionPolicy: updatedPolicy,
                    browserSettings: snapshot.browserSettings,
                    capabilitiesAtCapture: capabilityDescriptors,
                    capturedAt: snapshot.capturedAt
                )
                activeSnapshot = updatedSnapshot
            }
        } catch {
            lastError = .deactivationFailed(error.localizedDescription)
        }
        refreshCapabilities()
    }

    /// Reconciles persisted restriction state on launch against the authoritative SessionEngine recovery outcome.
    func reconcileOnLaunch(
        hasActiveSession: Bool,
        activeSessionID: UUID?,
        recoveredSnapshot: EnvironmentSnapshot?,
        integrityVerified: Bool = true
    ) {
        let loaded = recoveryStore.load()

        if !hasActiveSession {
            switch loaded {
            case .none:
                stateMachine = RestrictionStateMachine(initialState: .inactive)
                activeSnapshot = nil
            case .tampered(let reason):
                auditLog?.record(
                    eventType: .integrityVerificationFailure,
                    outcome: .failure,
                    safeContext: "Stale restriction state failed integrity check: \(reason)"
                )
                do {
                    try deactivateRestrictions(reason: .recoveryCleanup)
                    recoveryNotice = "Detected modified stale restriction state (\(reason)) and reset restrictions."
                } catch {
                    recoveryNotice = "Stale restriction cleanup failed: \(error.localizedDescription)"
                }
            case .loaded, .corrupted:
                Self.logger.info("Found stale restriction state for non-active session on launch; cleaning up.")
                do {
                    try deactivateRestrictions(reason: .recoveryCleanup)
                    recoveryNotice = "Cleaned up stale restriction state from a previous session."
                } catch {
                    recoveryNotice = "Stale restriction cleanup failed: \(error.localizedDescription)"
                }
            }
            refreshCapabilities()
            return
        }

        if case let .tampered(reason) = loaded {
            auditLog?.record(
                eventType: .integrityVerificationFailure,
                outcome: .failure,
                sessionID: activeSessionID,
                safeContext: "Restriction recovery file failed HMAC check: \(reason)"
            )
            markUncertain(reason: "Persisted restriction state failed integrity verification (\(reason)).")
            refreshCapabilities()
            return
        }

        guard integrityVerified else {
            markUncertain(reason: "Active session integrity verification failed; restriction enforcement status is uncertain.")
            refreshCapabilities()
            return
        }

        // Active session recovered.
        guard let recoveredSnapshot, let activeSessionID else {
            // No environment snapshot on a legacy Phase 2 session: ensure no stale restriction state blocks the user.
            if case .loaded = loaded {
                do {
                    try deactivateRestrictions(reason: .recoveryCleanup)
                } catch {
                    Self.logger.error("Failed clearing legacy stale restriction state: \(error.localizedDescription, privacy: .public)")
                    recoveryNotice = "Legacy restriction cleanup failed: \(error.localizedDescription)"
                }
            }
            refreshCapabilities()
            return
        }

        let outcome = activateRestrictions(for: recoveredSnapshot, sessionID: activeSessionID)
        switch outcome {
        case .activated:
            reconcileProviderHealth()
        case let .awaitingAuthorization(reason):
            markUncertain(reason: "App Guard could not re-engage automatically: \(reason)")
            recoveryNotice = "Session resumed, but App Guard could not re-engage automatically: \(reason)"
        case let .failed(error):
            markUncertain(reason: "Restriction recovery failed: \(error.localizedDescription)")
            recoveryNotice = "Session resumed, but restriction recovery failed: \(error.localizedDescription)"
        }
        refreshCapabilities()
    }

    func markUncertain(reason: String) {
        transitionSafely(to: .uncertain, reason: reason)
        lastError = .recoveryRequired(reason)
        recoveryNotice = reason
        refreshCapabilities()
    }

    func reconcileProviderHealth() {
        guard stateMachine.currentState == .active, let snapshot = activeSnapshot else { return }
        let applicable = allProviders().filter { $0.isApplicable(for: snapshot.restrictionPolicy) }
        for provider in applicable {
            switch provider.healthStatus() {
            case .active:
                continue
            case .inactive:
                markUncertain(reason: "Restriction provider '\(provider.providerID)' is unexpectedly inactive.")
                return
            case let .degraded(detail):
                markUncertain(reason: "Restriction provider '\(provider.providerID)' is degraded: \(detail)")
                return
            }
        }
    }

    func handleAppDidBecomeActive() {
        do {
            try appRestrictionProvider?.syncForegroundKioskPresentation()
        } catch {
            Self.logger.error("Failed syncing foreground kiosk presentation on becomeActive: \(error.localizedDescription, privacy: .public)")
        }
    }

    func handleAppWillResignActive() {
        do {
            try appRestrictionProvider?.syncForegroundKioskPresentation()
        } catch {
            Self.logger.error("Failed clearing foreground kiosk presentation on resignActive: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func allProviders() -> [any RestrictionProvider] {
        var list: [any RestrictionProvider] = [browserProvider]
        if let appRestrictionProvider {
            list.append(appRestrictionProvider)
        }
        list.append(contentsOf: additionalProviders)
        return list
    }

    private func hasAnyActiveProvider() -> Bool {
        allProviders().contains(where: \.isActive)
    }

    private func hasAnyResidualEnforcementState() -> Bool {
        allProviders().contains(where: \.hasResidualEnforcementState)
    }

    private func persistDeactivationState() throws {
        switch recoveryStore.load() {
        case let .loaded(record):
            try recoveryStore.save(
                PersistedRestrictionState(
                    schemaVersion: record.schemaVersion,
                    sessionID: record.sessionID,
                    environmentSnapshotID: record.environmentSnapshotID,
                    state: .deactivating,
                    activeProviderIDs: record.activeProviderIDs,
                    policy: record.policy,
                    updatedAt: Date(),
                    integrityTag: record.integrityTag
                )
            )
        case .tampered, .corrupted:
            // Keep the existing recovery artifact intact; cleanup can proceed, but it
            // must not replace evidence that failed integrity validation.
            return
        case .none:
            guard let activeSnapshot, let activeSessionID else {
                throw RestrictionEngineError.deactivationFailed(
                    "No persisted recovery record or active session snapshot is available."
                )
            }
            let activeProviderIDs = allProviders()
                .filter(\.hasResidualEnforcementState)
                .map(\.providerID)
            try recoveryStore.save(
                PersistedRestrictionState(
                    sessionID: activeSessionID,
                    environmentSnapshotID: activeSnapshot.snapshotID,
                    state: .deactivating,
                    activeProviderIDs: activeProviderIDs,
                    policy: activeSnapshot.restrictionPolicy
                )
            )
        }
    }

    private func persistState(sessionID: UUID, snapshot: EnvironmentSnapshot, activeProviderIDs: [String]) throws {
        let record = PersistedRestrictionState(
            sessionID: sessionID,
            environmentSnapshotID: snapshot.snapshotID,
            state: .active,
            activeProviderIDs: activeProviderIDs,
            policy: snapshot.restrictionPolicy,
            updatedAt: Date()
        )
        try recoveryStore.save(record)
    }

    private func recordBlockedAppEvent(_ event: BlockedAppEvent) {
        blockedAppEvents.insert(event, at: 0)
        if blockedAppEvents.count > 25 {
            blockedAppEvents.removeLast(blockedAppEvents.count - 25)
        }
    }

    private func buildStatusSummary(for policy: RestrictionPolicy?) -> RestrictionStatusSummary {
        let unavailable = [
            "System-wide Screen Time app shielding (FamilyControls/ManagedSettings unavailable on native macOS)",
            "System-wide network filtering in external browsers (requires Apple System Extension entitlement)"
        ]

        if stateMachine.currentState == .uncertain {
            return RestrictionStatusSummary(
                tone: .uncertain,
                headline: "Restriction Status Uncertain",
                detail: lastError?.localizedDescription ?? "StudyLock cannot verify that all expected restrictions are active. Re-engage restrictions or reset safely.",
                activeMechanisms: [],
                unavailableMechanisms: unavailable
            )
        }

        if stateMachine.currentState == .deactivationFailed {
            return RestrictionStatusSummary(
                tone: .deactivationFailed,
                headline: "Restriction Deactivation Failed",
                detail: lastError?.localizedDescription ?? "StudyLock could not confirm all restrictions deactivated. Retry cleanup before launching restricted apps.",
                activeMechanisms: [],
                unavailableMechanisms: unavailable
            )
        }

        if stateMachine.currentState == .recoveryRequired {
            return RestrictionStatusSummary(
                tone: .recoveryRequired,
                headline: "Restriction Recovery Required",
                detail: lastError?.localizedDescription ?? "A restriction cleanup step did not finish cleanly.",
                activeMechanisms: [],
                unavailableMechanisms: unavailable
            )
        }

        if let lastError, stateMachine.currentState == .failed {
            return RestrictionStatusSummary(
                tone: .failed,
                headline: "Restriction Activation Failed",
                detail: lastError.localizedDescription,
                activeMechanisms: [],
                unavailableMechanisms: unavailable
            )
        }

        if stateMachine.currentState == .active, let snapshot = activeSnapshot {
            var activeList: [String] = []
            if browserProvider.isActive && snapshot.restrictionPolicy.enforceBrowserAllowlist {
                activeList.append("StudyLock Browser Website Allowlist")
            }
            if let appGuard = appRestrictionProvider, appGuard.isActive {
                if snapshot.restrictionPolicy.enforceAppGuard {
                    activeList.append("Unsandboxed NSWorkspace App Guard")
                }
                if snapshot.restrictionPolicy.enableForegroundKioskOptions {
                    activeList.append("Foreground Kiosk Focus")
                }
            }

            if activeList.isEmpty {
                return RestrictionStatusSummary(
                    tone: .unrestricted,
                    headline: "Unrestricted Session Active",
                    detail: "Session timer and recovery are active with no restriction policies enabled.",
                    activeMechanisms: [],
                    unavailableMechanisms: unavailable
                )
            }

            let isBrowserOnly = activeList == ["StudyLock Browser Website Allowlist"]
            return RestrictionStatusSummary(
                tone: isBrowserOnly ? .browserOnly : .partial,
                headline: isBrowserOnly
                    ? "StudyLock Browser Restrictions Active"
                    : "Partial Restrictions Active (Supported macOS Scope)",
                detail: isBrowserOnly
                    ? "Website allowlists are enforced inside StudyLock's browser only. External browsers and apps are unrestricted."
                    : "Supported macOS restrictions are active, while OS-level Screen Time and external browser network filtering remain unavailable on native macOS.",
                activeMechanisms: activeList,
                unavailableMechanisms: unavailable
            )
        }

        // Pre-session evaluation for configuration UI.
        guard let policy else {
            return RestrictionStatusSummary(
                tone: .configuredOnly,
                headline: "Configured Environment",
                detail: "Select an environment to inspect supported restriction capabilities.",
                activeMechanisms: [],
                unavailableMechanisms: unavailable
            )
        }

        if !policy.hasAnyRestrictionEnabled {
            return RestrictionStatusSummary(
                tone: .unrestricted,
                headline: "Unrestricted Session",
                detail: "No browser or application restrictions will be activated for this policy.",
                activeMechanisms: [],
                unavailableMechanisms: unavailable
            )
        }

        if (policy.enforceAppGuard || policy.blockExternalBrowsers) &&
            authorizationManager.appGuardAuthorization != .authorized {
            return RestrictionStatusSummary(
                tone: .authorizationRequired,
                headline: "App Guard Authorization Required",
                detail: "Grant App Guard permission before starting with application restrictions, or switch to Browser-Focused Study.",
                activeMechanisms: policy.enforceBrowserAllowlist ? ["StudyLock Browser Website Allowlist (Ready)"] : [],
                unavailableMechanisms: unavailable
            )
        }

        var readyList: [String] = []
        if policy.enforceBrowserAllowlist {
            readyList.append("StudyLock Browser Website Allowlist")
        }
        if policy.enforceAppGuard {
            readyList.append("Unsandboxed NSWorkspace App Guard")
        }
        if policy.enableForegroundKioskOptions {
            readyList.append("Foreground Kiosk Focus")
        }

        return RestrictionStatusSummary(
            tone: policy.enforceAppGuard ? .partial : .browserOnly,
            headline: policy.enforceAppGuard ? "Supported Restrictions Ready (Partial OS Scope)" : "Browser-Only Restrictions Ready",
            detail: "Supported mechanisms are ready to activate on session start.",
            activeMechanisms: readyList,
            unavailableMechanisms: unavailable
        )
    }
}
