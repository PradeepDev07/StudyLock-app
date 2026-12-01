import Foundation
import Observation
import os

enum ProtectedGuardianAction: String, Sendable {
    case endSessionEarly
    case disableRestriction
    case modifyProtectedSettings
    case changeGuardianPassword
    case regenerateRecoveryKey
    case removeGuardian
    case resetUncertainRecovery

    var title: String {
        switch self {
        case .endSessionEarly: "End Protected Session Early"
        case .disableRestriction: "Disable Active Restriction"
        case .modifyProtectedSettings: "Modify Protected Settings"
        case .changeGuardianPassword: "Change Guardian Password"
        case .regenerateRecoveryKey: "Regenerate Recovery Key"
        case .removeGuardian: "Remove Guardian Protection"
        case .resetUncertainRecovery: "Reset Uncertain Session Recovery"
        }
    }

    var explanation: String {
        switch self {
        case .endSessionEarly:
            "Enter your Guardian password to cancel the active study session early and restore your environment."
        case .disableRestriction:
            "Enter your Guardian password before disabling or revoking active restrictions."
        case .modifyProtectedSettings:
            "Enter your Guardian password to modify protected security settings while a session is active."
        case .changeGuardianPassword:
            "Verify your current Guardian password before changing it."
        case .regenerateRecoveryKey:
            "Verify your current Guardian password to generate a new 24-character recovery key."
        case .removeGuardian:
            "Verify your Guardian password to remove Guardian credentials from this Mac."
        case .resetUncertainRecovery:
            "Verify your Guardian password to clear uncertain session recovery state."
        }
    }
}

enum GuardianSetupStage: Equatable, Sendable {
    case idle
    case awaitingRecoveryKeySaveConfirmation
    case awaitingRecoveryKeyVerification
    case completed
}

enum GuardianAuthorizationError: Error, Equatable, LocalizedError, Sendable {
    case notConfigured
    case setupIncomplete
    case passwordMismatch
    case invalidPassword(String)
    case wrongPassword(remainingFreeAttempts: Int, cooldownSeconds: TimeInterval)
    case wrongRecoveryKey(remainingFreeAttempts: Int, cooldownSeconds: TimeInterval)
    case invalidRecoveryKeyFormat
    case recoveryKeyConfirmationMismatch
    case rateLimited(channel: AuthorizationAttemptChannel, remainingSeconds: TimeInterval)
    case lockedSessionPreventsRemoval
    case keychainFailure(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Guardian authorization is not configured yet."
        case .setupIncomplete:
            "Complete recovery key verification before finishing Guardian setup."
        case .passwordMismatch:
            "Password and confirmation password do not match."
        case let .invalidPassword(detail):
            detail
        case let .wrongPassword(freeLeft, cooldown):
            if cooldown > 0 {
                "Incorrect Guardian password. Try again in \(Int(ceil(cooldown)))s."
            } else if freeLeft > 0 {
                "Incorrect Guardian password. \(freeLeft) attempt(s) remaining before cooldown."
            } else {
                "Incorrect Guardian password."
            }
        case let .wrongRecoveryKey(freeLeft, cooldown):
            if cooldown > 0 {
                "Invalid recovery key. Try again in \(Int(ceil(cooldown)))s."
            } else if freeLeft > 0 {
                "Invalid recovery key. \(freeLeft) attempt(s) remaining before cooldown."
            } else {
                "Invalid recovery key."
            }
        case .invalidRecoveryKeyFormat:
            "Enter a valid 24-character recovery key (e.g., XXXX-XXXX-XXXX-XXXX-XXXX-XXXX)."
        case .recoveryKeyConfirmationMismatch:
            "The recovery key you entered did not match the generated key. Check each group carefully."
        case let .rateLimited(channel, remaining):
            "\(channel.displayTitle) attempts are temporarily rate-limited. Wait \(Int(ceil(remaining)))s."
        case .lockedSessionPreventsRemoval:
            "Guardian credentials cannot be removed while a study session is active."
        case let .keychainFailure(detail):
            "Credential storage failed: \(detail)"
        }
    }
}

struct GuardianAuthorizationOutcome: Equatable, Sendable {
    let authorized: Bool
    let action: ProtectedGuardianAction
    let authorizedAt: Date
}

/// Centralized service owning Guardian credential setup, Keychain persistence,
/// recovery-key flow, persistent rate limiting, and security audit logging.
@MainActor
@Observable
final class GuardianAuthorizationService {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "GuardianAuthorizationService")

    private(set) var isConfigured: Bool = false
    private(set) var hasRecoveryKey: Bool = false
    private(set) var setupStage: GuardianSetupStage = .idle
    /// Held transiently in memory ONLY during setup or regeneration; cleared on completion/cancel.
    private(set) var pendingRecoveryKeyDisplay: String?
    private(set) var lastKeychainError: String?

    let rateLimiter: AuthorizationRateLimiter
    let auditLog: SecurityAuditLog

    private let keychain: any KeychainCredentialStoring
    private let integrityService: SessionIntegrityService
    private let iterations: Int

    private var pendingPasswordCredential: HashedCredential?
    private var pendingRecoveryCredential: HashedCredential?
    private var isRegeneratingRecoveryOnly = false

    init(
        keychain: any KeychainCredentialStoring = LegacyMacOSKeychainStore(),
        rateLimiter: AuthorizationRateLimiter? = nil,
        auditLog: SecurityAuditLog? = nil,
        integrityService: SessionIntegrityService? = nil,
        iterations: Int = PasswordHasher.defaultIterations
    ) {
        let resolvedIntegrity = integrityService ?? SessionIntegrityService(keychain: keychain)
        self.keychain = keychain
        self.integrityService = resolvedIntegrity
        self.rateLimiter = rateLimiter ?? AuthorizationRateLimiter(integrityService: resolvedIntegrity)
        self.auditLog = auditLog ?? SecurityAuditLog(integrityService: resolvedIntegrity)
        self.iterations = iterations
        refreshConfigurationStatus()
    }

    func refreshConfigurationStatus() {
        do {
            isConfigured = try keychain.exists(account: .guardianPassword)
            hasRecoveryKey = try keychain.exists(account: .guardianRecoveryKey)
            lastKeychainError = nil
        } catch {
            Self.logger.error("Failed checking Keychain Guardian status: \(error.localizedDescription, privacy: .public)")
            isConfigured = false
            hasRecoveryKey = false
            lastKeychainError = error.localizedDescription
        }
    }

    func passwordRateLimitStatus() -> RateLimitStatus {
        rateLimiter.status(for: .password)
    }

    func recoveryRateLimitStatus() -> RateLimitStatus {
        rateLimiter.status(for: .recoveryKey)
    }

    // MARK: - Setup & Recovery Key Generation

    @discardableResult
    func beginSetup(password: String, confirmPassword: String) throws -> String {
        do {
            try PasswordHasher.validateNewPassword(password)
        } catch {
            throw GuardianAuthorizationError.invalidPassword(error.localizedDescription)
        }
        guard password == confirmPassword else {
            throw GuardianAuthorizationError.passwordMismatch
        }

        let passwordHash: HashedCredential
        let recoveryKey: String
        let recoveryHash: HashedCredential
        do {
            passwordHash = try PasswordHasher.hashSecret(password, iterations: iterations)
            recoveryKey = try RecoveryKeyGenerator.generateFormattedKey()
            guard let normalized = RecoveryKeyGenerator.normalize(recoveryKey) else {
                throw GuardianAuthorizationError.invalidRecoveryKeyFormat
            }
            recoveryHash = try PasswordHasher.hashSecret(normalized, iterations: iterations)
        } catch let err as GuardianAuthorizationError {
            throw err
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }

        pendingPasswordCredential = passwordHash
        pendingRecoveryCredential = recoveryHash
        pendingRecoveryKeyDisplay = recoveryKey
        isRegeneratingRecoveryOnly = false
        setupStage = .awaitingRecoveryKeySaveConfirmation
        return recoveryKey
    }

    @discardableResult
    func beginRecoveryKeyRegeneration(currentPassword: String, sessionID: UUID? = nil) throws -> String {
        _ = try verifyForProtectedAction(.regenerateRecoveryKey, password: currentPassword, sessionID: sessionID)

        let recoveryKey: String
        let recoveryHash: HashedCredential
        do {
            recoveryKey = try RecoveryKeyGenerator.generateFormattedKey()
            guard let normalized = RecoveryKeyGenerator.normalize(recoveryKey) else {
                throw GuardianAuthorizationError.invalidRecoveryKeyFormat
            }
            recoveryHash = try PasswordHasher.hashSecret(normalized, iterations: iterations)
        } catch let err as GuardianAuthorizationError {
            throw err
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }

        pendingPasswordCredential = nil
        pendingRecoveryCredential = recoveryHash
        pendingRecoveryKeyDisplay = recoveryKey
        isRegeneratingRecoveryOnly = true
        setupStage = .awaitingRecoveryKeySaveConfirmation
        return recoveryKey
    }

    func confirmRecoveryKeySaved() {
        guard setupStage == .awaitingRecoveryKeySaveConfirmation else { return }
        setupStage = .awaitingRecoveryKeyVerification
    }

    func completeSetupVerification(enteredRecoveryKey: String) throws {
        guard setupStage == .awaitingRecoveryKeyVerification || setupStage == .awaitingRecoveryKeySaveConfirmation,
              let stagedRecovery = pendingRecoveryCredential else {
            throw GuardianAuthorizationError.setupIncomplete
        }
        guard let normalized = RecoveryKeyGenerator.normalize(enteredRecoveryKey) else {
            throw GuardianAuthorizationError.invalidRecoveryKeyFormat
        }
        let matches = try PasswordHasher.verify(secret: normalized, against: stagedRecovery)
        guard matches else {
            throw GuardianAuthorizationError.recoveryKeyConfirmationMismatch
        }

        do {
            try integrityService.ensureSigningKeyExists()
            if !isRegeneratingRecoveryOnly, let stagedPassword = pendingPasswordCredential {
                try keychain.writeCodable(stagedPassword, for: .guardianPassword)
            }
            try keychain.writeCodable(stagedRecovery, for: .guardianRecoveryKey)
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }

        clearTransientSetupState()
        setupStage = .completed
        rateLimiter.resetAll()
        refreshConfigurationStatus()

        if isRegeneratingRecoveryOnly {
            auditLog.record(
                eventType: .recoverySetup,
                outcome: .success,
                safeContext: "Guardian recovery key regenerated and verified."
            )
        } else {
            auditLog.record(
                eventType: .guardianSetup,
                outcome: .success,
                safeContext: "Guardian password configured in Keychain (PBKDF2-HMAC-SHA256)."
            )
            auditLog.record(
                eventType: .recoverySetup,
                outcome: .success,
                safeContext: "24-character recovery key verified and stored as salted hash."
            )
        }
        isRegeneratingRecoveryOnly = false
    }

    func cancelPendingSetup() {
        clearTransientSetupState()
        isRegeneratingRecoveryOnly = false
        setupStage = .idle
    }

    // MARK: - Verification & Protected Actions

    func verifyForProtectedAction(
        _ action: ProtectedGuardianAction,
        password: String,
        sessionID: UUID? = nil
    ) throws -> GuardianAuthorizationOutcome {
        guard isConfigured else {
            throw GuardianAuthorizationError.notConfigured
        }

        let currentLimit = rateLimiter.status(for: .password)
        if currentLimit.isLockedOut {
            auditLog.record(
                eventType: .authorizationAttempt,
                outcome: .blocked,
                sessionID: sessionID,
                safeContext: "Blocked \(action.rawValue): password rate limit active (\(Int(ceil(currentLimit.remainingCooldownSeconds)))s remaining)."
            )
            throw GuardianAuthorizationError.rateLimited(
                channel: .password,
                remainingSeconds: currentLimit.remainingCooldownSeconds
            )
        }

        let stored: HashedCredential
        do {
            guard let loaded = try keychain.readCodable(HashedCredential.self, for: .guardianPassword) else {
                isConfigured = false
                throw GuardianAuthorizationError.notConfigured
            }
            stored = loaded
        } catch let authErr as GuardianAuthorizationError {
            throw authErr
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }

        let matched: Bool
        do {
            matched = try PasswordHasher.verify(secret: password, against: stored)
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }

        if matched {
            rateLimiter.recordSuccess(for: .password)
            auditLog.record(
                eventType: .authorizationSuccess,
                outcome: .success,
                sessionID: sessionID,
                safeContext: "Guardian authorized action: \(action.rawValue)."
            )
            return GuardianAuthorizationOutcome(authorized: true, action: action, authorizedAt: Date())
        } else {
            let updatedLimit = rateLimiter.recordFailedAttempt(for: .password)
            auditLog.record(
                eventType: .authorizationFailure,
                outcome: .failure,
                sessionID: sessionID,
                safeContext: "Failed password for \(action.rawValue) (attempt #\(updatedLimit.failedAttempts))."
            )
            if updatedLimit.isLockedOut {
                auditLog.record(
                    eventType: .rateLimitActivated,
                    outcome: .warning,
                    sessionID: sessionID,
                    safeContext: "Password cooldown activated for \(Int(ceil(updatedLimit.remainingCooldownSeconds)))s."
                )
            }
            throw GuardianAuthorizationError.wrongPassword(
                remainingFreeAttempts: updatedLimit.freeAttemptsRemaining,
                cooldownSeconds: updatedLimit.remainingCooldownSeconds
            )
        }
    }

    func changePassword(
        currentPassword: String,
        newPassword: String,
        confirmPassword: String,
        sessionID: UUID? = nil
    ) throws {
        _ = try verifyForProtectedAction(.changeGuardianPassword, password: currentPassword, sessionID: sessionID)
        do {
            try PasswordHasher.validateNewPassword(newPassword)
        } catch {
            throw GuardianAuthorizationError.invalidPassword(error.localizedDescription)
        }
        guard newPassword == confirmPassword else {
            throw GuardianAuthorizationError.passwordMismatch
        }

        do {
            let newHash = try PasswordHasher.hashSecret(newPassword, iterations: iterations)
            try keychain.writeCodable(newHash, for: .guardianPassword)
            auditLog.record(
                eventType: .guardianCredentialChanged,
                outcome: .success,
                sessionID: sessionID,
                safeContext: "Guardian password rotated."
            )
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }
    }

    func recoverAndResetPassword(
        enteredRecoveryKey: String,
        newPassword: String,
        confirmPassword: String,
        sessionID: UUID? = nil
    ) throws {
        let limit = rateLimiter.status(for: .recoveryKey)
        if limit.isLockedOut {
            auditLog.record(
                eventType: .recoveryAttempt,
                outcome: .blocked,
                sessionID: sessionID,
                safeContext: "Blocked recovery attempt: cooldown active (\(Int(ceil(limit.remainingCooldownSeconds)))s)."
            )
            throw GuardianAuthorizationError.rateLimited(
                channel: .recoveryKey,
                remainingSeconds: limit.remainingCooldownSeconds
            )
        }

        guard let normalized = RecoveryKeyGenerator.normalize(enteredRecoveryKey) else {
            throw GuardianAuthorizationError.invalidRecoveryKeyFormat
        }
        do {
            try PasswordHasher.validateNewPassword(newPassword)
        } catch {
            throw GuardianAuthorizationError.invalidPassword(error.localizedDescription)
        }
        guard newPassword == confirmPassword else {
            throw GuardianAuthorizationError.passwordMismatch
        }

        let storedRecovery: HashedCredential
        do {
            guard let loaded = try keychain.readCodable(HashedCredential.self, for: .guardianRecoveryKey) else {
                throw GuardianAuthorizationError.notConfigured
            }
            storedRecovery = loaded
        } catch let authErr as GuardianAuthorizationError {
            throw authErr
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }

        let matched = try PasswordHasher.verify(secret: normalized, against: storedRecovery)
        guard matched else {
            let updatedLimit = rateLimiter.recordFailedAttempt(for: .recoveryKey)
            auditLog.record(
                eventType: .recoveryFailure,
                outcome: .failure,
                sessionID: sessionID,
                safeContext: "Invalid recovery key entered (attempt #\(updatedLimit.failedAttempts))."
            )
            if updatedLimit.isLockedOut {
                auditLog.record(
                    eventType: .rateLimitActivated,
                    outcome: .warning,
                    sessionID: sessionID,
                    safeContext: "Recovery key cooldown activated for \(Int(ceil(updatedLimit.remainingCooldownSeconds)))s."
                )
            }
            throw GuardianAuthorizationError.wrongRecoveryKey(
                remainingFreeAttempts: updatedLimit.freeAttemptsRemaining,
                cooldownSeconds: updatedLimit.remainingCooldownSeconds
            )
        }

        do {
            let newPasswordHash = try PasswordHasher.hashSecret(newPassword, iterations: iterations)
            try keychain.writeCodable(newPasswordHash, for: .guardianPassword)
            rateLimiter.recordSuccess(for: .recoveryKey)
            rateLimiter.recordSuccess(for: .password)
            refreshConfigurationStatus()
            auditLog.record(
                eventType: .recoverySuccess,
                outcome: .success,
                sessionID: sessionID,
                safeContext: "Guardian password reset via verified recovery key; prior verifier invalidated."
            )
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }
    }

    func removeGuardian(currentPassword: String, isSessionLocked: Bool) throws {
        guard !isSessionLocked else {
            throw GuardianAuthorizationError.lockedSessionPreventsRemoval
        }
        _ = try verifyForProtectedAction(.removeGuardian, password: currentPassword, sessionID: nil)
        do {
            try keychain.delete(account: .guardianPassword)
            try keychain.delete(account: .guardianRecoveryKey)
            rateLimiter.resetAll()
            clearTransientSetupState()
            setupStage = .idle
            refreshConfigurationStatus()
            auditLog.record(
                eventType: .guardianRemoved,
                outcome: .warning,
                safeContext: "Guardian password and recovery credentials removed from Keychain."
            )
        } catch {
            throw GuardianAuthorizationError.keychainFailure(error.localizedDescription)
        }
    }

    private func clearTransientSetupState() {
        pendingRecoveryKeyDisplay = nil
        pendingPasswordCredential = nil
        pendingRecoveryCredential = nil
    }
}
