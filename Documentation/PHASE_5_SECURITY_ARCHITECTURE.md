# StudyLock — Phase 5 Security Architecture

## 1. Centralized Guardian Authorization (`GuardianAuthorizationService`)
- All credential setup, verification, password change, recovery-key validation/regeneration, and credential removal flow exclusively through [GuardianAuthorizationService.swift](file:///workspaces/StudyLock-app/StudyLock/Core/Security/GuardianAuthorizationService.swift).
- SwiftUI views never read or write Keychain items directly; protected actions (`ProtectedGuardianAction`) route through `AppCoordinator.requestProtectedAction(...)` and [GuardianAuthPromptSheet.swift](file:///workspaces/StudyLock-app/StudyLock/Features/Security/GuardianAuthPromptSheet.swift).
- `SessionEngine.cancelActiveSession(guardianOutcome:)` and `resetUncertainSession(guardianOutcome:)` enforce a verified `GuardianAuthorizationOutcome` whenever `guardianService.isConfigured == true`.

## 2. Password Hashing & Recovery Key Cryptography (`PasswordHasher` / `RecoveryKeyGenerator`)
- **Password Hashing:** `CommonCrypto` `CCKeyDerivationPBKDF` (`kCCPBKDF2`, `kCCPRFHmacAlgSHA256`), 32-byte CSPRNG salt from `SecRandomCopyBytes`, 32-byte derived key, `310,000` iterations (OWASP PBKDF2-HMAC-SHA256 baseline).
- **Constant-Time Verification:** `PasswordHasher.timingSafeEqual(_:_:)` compares derived keys in constant time and zeroizes temporary key/password byte buffers after derivation.
- **Recovery Key:** 24-character unambiguous Crockford-style 32-symbol alphabet (`23456789ABCDEFGHJKLMNPQRSTUVWXYZ`, 5 bits/character = 120 bits entropy) generated via `SecRandomCopyBytes`, shown once during setup/regeneration, and verified via mandatory user re-entry before storing only a salted PBKDF2 verifier.

## 3. macOS Keychain Storage (`LegacyMacOSKeychainStore`)
- Stores versioned `HashedCredential` JSON verifiers (`guardian.password.v1`, `guardian.recovery.v1`) and a 256-bit HMAC key (`integrity.hmac_key.v1`) under `kSecClassGenericPassword` (`service: com.studylock.app.security`).
- Deliberately omits `kSecUseDataProtectionKeychain` because StudyLock uses manual ad-hoc CI signing (`CODE_SIGN_IDENTITY = "-"`), where Data Protection Keychain fails with `errSecMissingEntitlement` (`-34018`).

## 4. Persistent Rate Limiting (`AuthorizationRateLimiter`)
- Separate counters and schedules for `.password` (`[30, 60, 180, 300]` seconds after 3 free attempts) and `.recoveryKey` (`[60, 180, 600]` seconds after 3 free attempts).
- Cooldown anchors both `mach_continuous_time()` + `kern.bootuuid` (immune to same-boot wall-clock tampering) and wall-clock `Date` (persists across reboots).
- Persisted as an HMAC-SHA256 signed envelope (`rate_limit_state.json`). Tampering or corruption activates a conservative safety cooldown rather than resetting attempt counts.

## 5. Session Integrity & Hardened Recovery (`SessionIntegrityService` / `RestrictionEngine`)
- Signs `SessionIntegrityManifest` (`schemaVersion = 1`: `sessionID`, `sessionGeneration`, `startedAt`, `plannedEndAt`, `durationSeconds`, `environmentSnapshotID`, `restrictionPolicy`, `sessionState`, `capturedAt`) into `ActiveSessionSnapshot` (`schemaVersion = 3`) and `StudySessionRecord`, plus `PersistedRestrictionState` (`schemaVersion = 2`).
- Launch recovery verifies both HMAC signatures and cross-store consistency (`StudySessionRecord` vs `ActiveSessionSnapshot` vs `EnvironmentSnapshot`).
- On integrity failure or degraded/unverified provider health, `RestrictionEngine` enters `.uncertain` (never falsely showing active protection) and surfaces explicit recovery choices (`Re-engage Supported Restrictions` or `Authorized Reset & End Session`).

## 6. Tamper-Evident Audit Log (`SecurityAuditLog`)
- Persists `security_audit.json` with SHA-256 HMAC chaining (`previousEventHMAC` -> `eventHMAC`) across up to 500 recent events.
- Sanitizes context strings and strictly excludes passwords, recovery keys, URLs, and browsing content.

## 7. Force-Quit Protection (`WatchdogService`)
- Installs and arms `~/Library/LaunchAgents/com.studylock.watchdog.plist` **automatically for every locked session**, including when the user has not opted into a persistent install (`AppPreferences.watchdogEnabled` only controls whether the plist survives while idle).
- Uses `KeepAlive.PathState` watching `watchdog_armed.flag` and `ThrottleInterval = 15`.
- Runs one long-lived watcher that checks `pgrep -x StudyLock` every 2 seconds and opens StudyLock only when the process is absent. A short-lived `open` command under `KeepAlive.PathState` would be restarted every throttle interval and steal focus; the watcher avoids that loop.
- Force Quit / `kill -9` sends `SIGKILL` and skips `applicationShouldTerminate` / `willTerminate`, so the watcher relaunches StudyLock and `recoverOnLaunch()` re-engages restrictions before the UI is usable. App Translocation paths are handled by launching through the bundle identifier when needed.
- Disarms automatically on normal completion, authorized cancellation, and any normal quit that macOS allows to proceed (`willTerminate`). While a session is locked, an ordinary `Cmd+Q` is blocked by `applicationShouldTerminate` until the session ends or the Guardian authorizes a controlled quit.
- Loop breaker: 3 launches within 90 seconds disarms only when no locked session is persisted. When a locked session is persisted, it records the loop after 8 launches in 180 seconds but **never removes the armed flag**, so repeated force quits cannot disable the lock.
