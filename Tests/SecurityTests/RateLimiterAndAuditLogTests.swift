import XCTest
@testable import StudyLock

final class RateLimiterAndAuditLogTests: XCTestCase {
    @MainActor
    func testRateLimiterProgressiveDelayPersistenceClockImmunityAndTamperFallback() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockRateLimitTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("rate_limit_state.json")

        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = MockClockSource(now: start, continuousUptimeSeconds: 5_000, bootSessionID: "BOOT-1")

        let limiter = AuthorizationRateLimiter(clock: clock, integrityService: integrity, fileURL: fileURL)

        // 3 free attempts before progressive delay
        for expectedRemaining in [2, 1, 0] {
            let status = limiter.recordFailedAttempt(for: .password)
            XCTAssertEqual(status.freeAttemptsRemaining, expectedRemaining)
            XCTAssertFalse(status.isLockedOut)
        }

        // 4th attempt triggers 30s cooldown; separate recovery channel remains unaffected
        let fourth = limiter.recordFailedAttempt(for: .password)
        XCTAssertTrue(fourth.isLockedOut)
        XCTAssertEqual(fourth.remainingCooldownSeconds, 30, accuracy: 0.5)
        XCTAssertFalse(limiter.status(for: .recoveryKey).isLockedOut)

        // Rolling wall clock forward by 2 hours on the same boot must NOT bypass continuous-time cooldown
        clock.setWallClockOnly(start.addingTimeInterval(7200))
        XCTAssertTrue(limiter.status(for: .password).isLockedOut)
        XCTAssertEqual(limiter.status(for: .password).remainingCooldownSeconds, 30, accuracy: 0.5)

        // Restarting app (reloading from disk) preserves active cooldown
        let reloaded = AuthorizationRateLimiter(clock: clock, integrityService: integrity, fileURL: fileURL)
        XCTAssertTrue(reloaded.status(for: .password).isLockedOut)

        // Advancing real continuous time expires cooldown; reboot also checks wall clock
        clock.advance(seconds: 31)
        XCTAssertFalse(reloaded.status(for: .password).isLockedOut)

        // Success resets failure counter
        reloaded.recordSuccess(for: .password)
        XCTAssertEqual(reloaded.status(for: .password).failedAttempts, 0)
        XCTAssertEqual(reloaded.status(for: .password).freeAttemptsRemaining, 3)

        // Tampering with persisted JSON triggers safety cooldown rather than clearing lockouts
        try Data("{\"tampered\":true}".utf8).write(to: fileURL, options: [.atomic])
        let tamperedReload = AuthorizationRateLimiter(clock: clock, integrityService: integrity, fileURL: fileURL)
        XCTAssertTrue(tamperedReload.detectedTamperOrCorruption)
        XCTAssertTrue(tamperedReload.status(for: .password).isLockedOut)
    }

    @MainActor
    func testAuditLogChainingTamperDetectionAndZeroSecretLeakage() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockAuditTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let auditURL = tempDir.appendingPathComponent("security_audit.json")

        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000))
        let auditLog = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: auditURL)
        let guardian = GuardianAuthorizationService(
            keychain: keychain,
            rateLimiter: AuthorizationRateLimiter(clock: clock, integrityService: integrity, fileURL: tempDir.appendingPathComponent("rl.json")),
            auditLog: auditLog,
            integrityService: integrity,
            iterations: 10_000
        )

        let secretPassword = "UltraSecretPassword!99"
        let recoveryKey = try guardian.beginSetup(password: secretPassword, confirmPassword: secretPassword)
        guardian.confirmRecoveryKeySaved()
        try guardian.completeSetupVerification(enteredRecoveryKey: recoveryKey)
        _ = try? guardian.verifyForProtectedAction(.endSessionEarly, password: "WrongAttemptPassword", sessionID: UUID())
        try guardian.recoverAndResetPassword(
            enteredRecoveryKey: recoveryKey,
            newPassword: "ResetSecretPassword!88",
            confirmPassword: "ResetSecretPassword!88"
        )

        XCTAssertTrue(auditLog.chainStatus.isHealthy)
        XCTAssertGreaterThanOrEqual(auditLog.events.count, 5)

        // Verify persisted audit JSON leaks zero secrets
        let rawAuditText = try String(contentsOf: auditURL, encoding: .utf8)
        XCTAssertFalse(rawAuditText.contains(secretPassword))
        XCTAssertFalse(rawAuditText.contains("ResetSecretPassword!88"))
        XCTAssertFalse(rawAuditText.contains(recoveryKey))
        XCTAssertFalse(rawAuditText.contains("WrongAttemptPassword"))

        // Reload verifies intact chain
        let reloaded = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: auditURL)
        XCTAssertTrue(reloaded.chainStatus.isHealthy)

        // Tamper with an event's safeContext on disk -> chain verification catches tampering
        let tamperedText = rawAuditText.replacingOccurrences(of: "Guardian password rotated.", with: "Tampered")
            .replacingOccurrences(of: "PBKDF2-HMAC-SHA256", with: "TAMPERED-CONTEXT")
        XCTAssertNotEqual(tamperedText, rawAuditText)
        try tamperedText.write(to: auditURL, atomically: true, encoding: .utf8)
        let tamperedReload = SecurityAuditLog(integrityService: integrity, clock: clock, fileURL: auditURL)
        XCTAssertFalse(tamperedReload.chainStatus.isHealthy)
    }
}
