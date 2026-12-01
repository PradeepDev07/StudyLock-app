import XCTest
@testable import StudyLock

final class GuardianAndRecoveryKeyTests: XCTestCase {
    func testPasswordHasherSaltedPBKDF2AndConstantTimeVerify() throws {
        let hash1 = try PasswordHasher.hashSecret("CorrectHorse99!", iterations: 10_000)
        let hash2 = try PasswordHasher.hashSecret("CorrectHorse99!", iterations: 10_000)

        XCTAssertEqual(hash1.algorithm, "PBKDF2-HMAC-SHA256")
        XCTAssertEqual(hash1.salt.count, 32)
        XCTAssertEqual(hash1.derivedKey.count, 32)
        XCTAssertNotEqual(hash1.salt, hash2.salt)
        XCTAssertNotEqual(hash1.derivedKey, hash2.derivedKey)

        XCTAssertTrue(try PasswordHasher.verify(secret: "CorrectHorse99!", against: hash1))
        XCTAssertFalse(try PasswordHasher.verify(secret: "WrongPassword!", against: hash1))

        XCTAssertThrowsError(try PasswordHasher.validateNewPassword("short")) { error in
            XCTAssertEqual(error as? PasswordHashingError, .passwordTooShort(minimum: 8))
        }
        XCTAssertTrue(PasswordHasher.timingSafeEqual(Data([1, 2, 3]), Data([1, 2, 3])))
        XCTAssertFalse(PasswordHasher.timingSafeEqual(Data([1, 2, 3]), Data([1, 2, 4])))
        XCTAssertFalse(PasswordHasher.timingSafeEqual(Data([1, 2]), Data([1, 2, 3])))
    }

    func testRecoveryKeyGeneratorEntropyFormatAndNormalization() throws {
        let key1 = try RecoveryKeyGenerator.generateFormattedKey()
        let key2 = try RecoveryKeyGenerator.generateFormattedKey()
        XCTAssertNotEqual(key1, key2)
        XCTAssertEqual(key1.split(separator: "-").count, 6)

        let normalized = try XCTUnwrap(RecoveryKeyGenerator.normalize("  \(key1.lowercased())  "))
        XCTAssertEqual(normalized.count, 24)
        XCTAssertNil(RecoveryKeyGenerator.normalize("SHORT-KEY"))
        // Ambiguous characters (0, 1, I, O) must be rejected cleanly.
        XCTAssertNil(RecoveryKeyGenerator.normalize("0000-1111-IIII-OOOO-2222-3333"))
    }

    @MainActor
    func testGuardianSetupVerificationChangeRecoveryAndRemoval() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockGuardianTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let clock = MockClockSource()
        let limiter = AuthorizationRateLimiter(
            clock: clock,
            integrityService: integrity,
            fileURL: tempDir.appendingPathComponent("rate_limit.json")
        )
        let audit = SecurityAuditLog(
            integrityService: integrity,
            clock: clock,
            fileURL: tempDir.appendingPathComponent("audit.json")
        )
        let service = GuardianAuthorizationService(
            keychain: keychain,
            rateLimiter: limiter,
            auditLog: audit,
            integrityService: integrity,
            iterations: 10_000
        )

        XCTAssertFalse(service.isConfigured)

        // Password mismatch & short password rejected
        XCTAssertThrowsError(try service.beginSetup(password: "short", confirmPassword: "short"))
        XCTAssertThrowsError(try service.beginSetup(password: "ValidPass123", confirmPassword: "OtherPass123"))

        // Setup requires recovery key confirmation & verification before persisting to Keychain
        let generatedKey = try service.beginSetup(password: "GuardianPass123!", confirmPassword: "GuardianPass123!")
        XCTAssertEqual(service.setupStage, .awaitingRecoveryKeySaveConfirmation)
        XCTAssertFalse(service.isConfigured)
        XCTAssertEqual(service.pendingRecoveryKeyDisplay, generatedKey)

        service.confirmRecoveryKeySaved()
        XCTAssertEqual(service.setupStage, .awaitingRecoveryKeyVerification)

        // Wrong confirmation key fails and does not complete setup
        XCTAssertThrowsError(try service.completeSetupVerification(enteredRecoveryKey: "2222-3333-4444-5555-6666-7777")) { err in
            XCTAssertEqual(err as? GuardianAuthorizationError, .recoveryKeyConfirmationMismatch)
        }
        XCTAssertFalse(service.isConfigured)

        // Correct confirmation key completes setup and clears plaintext recovery key from display
        try service.completeSetupVerification(enteredRecoveryKey: generatedKey)
        XCTAssertTrue(service.isConfigured)
        XCTAssertTrue(service.hasRecoveryKey)
        XCTAssertNil(service.pendingRecoveryKeyDisplay)

        // Protected action verify succeeds with correct password, fails with wrong password
        let outcome = try service.verifyForProtectedAction(.endSessionEarly, password: "GuardianPass123!", sessionID: UUID())
        XCTAssertTrue(outcome.authorized)

        XCTAssertThrowsError(try service.verifyForProtectedAction(.endSessionEarly, password: "WrongPassword")) { err in
            guard case .wrongPassword = err as? GuardianAuthorizationError else {
                return XCTFail("Expected wrongPassword, got \(err)")
            }
        }

        // Change password
        try service.changePassword(
            currentPassword: "GuardianPass123!",
            newPassword: "NewGuardianPass456!",
            confirmPassword: "NewGuardianPass456!"
        )
        XCTAssertThrowsError(try service.verifyForProtectedAction(.modifyProtectedSettings, password: "GuardianPass123!"))
        XCTAssertTrue(try service.verifyForProtectedAction(.modifyProtectedSettings, password: "NewGuardianPass456!").authorized)

        // Recovery key resets password and invalidates old password
        try service.recoverAndResetPassword(
            enteredRecoveryKey: generatedKey.lowercased(),
            newPassword: "RecoveredPass789!",
            confirmPassword: "RecoveredPass789!"
        )
        XCTAssertThrowsError(try service.verifyForProtectedAction(.endSessionEarly, password: "NewGuardianPass456!"))
        XCTAssertTrue(try service.verifyForProtectedAction(.endSessionEarly, password: "RecoveredPass789!").authorized)

        // Regenerate recovery key invalidates previous recovery key
        let regeneratedKey = try service.beginRecoveryKeyRegeneration(currentPassword: "RecoveredPass789!")
        service.confirmRecoveryKeySaved()
        try service.completeSetupVerification(enteredRecoveryKey: regeneratedKey)
        XCTAssertNotEqual(generatedKey, regeneratedKey)
        XCTAssertThrowsError(
            try service.recoverAndResetPassword(
                enteredRecoveryKey: generatedKey,
                newPassword: "ShouldFail123!",
                confirmPassword: "ShouldFail123!"
            )
        )

        // Cannot remove Guardian while locked; succeeds when unlocked
        XCTAssertThrowsError(try service.removeGuardian(currentPassword: "RecoveredPass789!", isSessionLocked: true)) { err in
            XCTAssertEqual(err as? GuardianAuthorizationError, .lockedSessionPreventsRemoval)
        }
        try service.removeGuardian(currentPassword: "RecoveredPass789!", isSessionLocked: false)
        XCTAssertFalse(service.isConfigured)
        XCTAssertFalse(service.hasRecoveryKey)
    }

    @MainActor
    func testKeychainFailureIsSurfacedCleanly() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockKeychainErr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let service = GuardianAuthorizationService(
            keychain: keychain,
            rateLimiter: AuthorizationRateLimiter(integrityService: integrity, fileURL: tempDir.appendingPathComponent("rl.json")),
            auditLog: SecurityAuditLog(integrityService: integrity, fileURL: tempDir.appendingPathComponent("audit.json")),
            integrityService: integrity,
            iterations: 10_000
        )

        let key = try service.beginSetup(password: "ValidPass123", confirmPassword: "ValidPass123")
        service.confirmRecoveryKeySaved()
        keychain.simulatedWriteError = KeychainStoreError.unexpectedStatus(-25308, "User interaction is not allowed.")

        XCTAssertThrowsError(try service.completeSetupVerification(enteredRecoveryKey: key)) { err in
            guard case .keychainFailure = err as? GuardianAuthorizationError else {
                return XCTFail("Expected keychainFailure, got \(err)")
            }
        }
    }
}
