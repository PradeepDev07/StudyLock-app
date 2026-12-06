# StudyLock — Phase 5 Implementation Plan
## Accountability, Anti-Bypass, Recovery & Reliability Hardening

**Approved Configuration:**
- **Force-Quit Protection:** Automatically installed and armed for every locked session (`WatchdogService` behind `LaunchctlControlling`, `PathState` `KeepAlive`, `ThrottleInterval = 15s`, persisted-lock-aware loop breaker, one-click uninstall).
- **Guardian Enforcement Mode:** Opt-in Guardian setup; once configured, strictly required for early session cancellation, quit-during-lock, mid-session App Guard revocation, and credential modifications.
- **Cryptography & Storage:** `CommonCrypto` `CCKeyDerivationPBKDF` (`PBKDF2-HMAC-SHA256`, 32-byte `SecRandomCopyBytes` salt, 32-byte derived key, `310,000` iterations) + Legacy macOS Keychain (`SecItemAdd` / `SecItemCopyMatching` / `SecItemUpdate` / `SecItemDelete` without `kSecUseDataProtectionKeychain`, compatible with ad-hoc CI signing) + `CryptoKit` `HMAC<SHA256>` for session/snapshot/audit integrity.

---

## 1. Current Baseline Audit (Rule 0)
- **Branch & Working Tree:** `main` @ `e258ad5` (`origin/main`), clean working tree.
- **Verified CI Status:** GitHub Actions run [#46666076670](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46666076670) (`d54c318`, `macos-26` `arm64`, macOS `26.7.2`, Xcode `26.6`, Apple Swift `6.3.3` in Swift `6.0` mode) — **68 / 68** tests passing, `0` Swift compiler warnings, Release `arm64` + `codesign --verify --strict` passed, `StudyLock-arm64.zip` packaged.
- **Reusable Existing Infrastructure:**
  - `SessionState.guardianAuth` & `SessionStateMachine` (`guardianVerified: true` guard)
  - `SessionEngine` (authoritative lifecycle, `ClockSource` continuous uptime + `bootSessionID`, rollback, launch recovery)
  - `ActiveSessionSnapshotStore` (v2) & `RestrictionRecoveryStore`
  - `RestrictionEngine` & `RestrictionAuthorizationManager`
  - `AppDelegate.applicationShouldTerminate`
- **Identified Gaps Fixed in Phase 5:**
  1. Unauthenticated early cancellation & quit (`guardianVerified: true` passed unconditionally).
  2. Mid-session `Revoke App Guard Permission` clickable without Guardian auth.
  3. Unsigned JSON recovery files (`active_session.json`, `restriction_state.json`) and no cross-record integrity manifest.
  4. Missing `.uncertain` restriction state when provider state or integrity cannot be verified on recovery.
  5. Missing persistent rate limiting, recovery key system, and tamper-evident security audit log.

---

## 2. Phase 5 Architecture

```
Core/Security/
├── PasswordHasher.swift              PBKDF2-HMAC-SHA256 + SecRandomCopyBytes + RecoveryKeyGenerator + timingSafeEqual
├── KeychainCredentialStore.swift     KeychainCredentialStoring protocol + LegacyMacOSKeychainStore + InMemoryKeychainStore
├── AuthorizationRateLimiter.swift    Persistent, continuous-time-anchored, HMAC-protected backoff limiter
├── SecurityAuditLog.swift            Chained HMAC-SHA256 append-only audit log (zero secrets / URLs)
├── SessionIntegrityService.swift     HMAC-SHA256 manifest + snapshot + restriction state verification
└── GuardianAuthorizationService.swift Centralized auth, setup/recovery wizard state, rate limiting, and audit logging

Core/System/
└── WatchdogService.swift             Opt-in LaunchAgent (PathState KeepAlive + ThrottleInterval + WatchdogLoopGuard)

Features/Security/
├── GuardianSetupSheet.swift          Password + 24-char recovery key generation, copy, save-confirm, & re-entry verify
├── GuardianAuthPromptSheet.swift     Protected action auth prompt + rate limit countdown + recovery key reset flow
└── AuditLogView.swift                Security audit event history + HMAC chain status
```

---

## 3. Incremental Stages
1. **Stage 1–2:** `PasswordHasher`, `RecoveryKeyGenerator`, `KeychainCredentialStore` (`LegacyMacOSKeychainStore`).
2. **Stage 3–4:** `AuthorizationRateLimiter`, `SecurityAuditLog`, `GuardianAuthorizationService` (setup, verify, change, recovery, removal).
3. **Stage 5–6:** `SessionIntegrityService`, `ActiveSessionSnapshotStore` v3 (`integrityTag` + `sessionGeneration` + v1/v2 migration), `RestrictionRecoveryStore` integrity tags, `RestrictionLifecycleState.uncertain`, `SessionEngine` & `RestrictionEngine` recovery hardening.
4. **Stage 7–8:** `WatchdogService` force-quit protection with an automatically armed `LaunchAgent` and persisted-lock-aware loop breaker.
5. **Stage 9–10:** Guardian Setup/Auth/Audit UI, `SettingsView`, `ActiveSessionView`, `SessionSetupView`, `RootContainerView`, and comprehensive `Tests/SecurityTests/`.
6. **Stage 11–13:** Documentation (`PHASE_5_SECURITY_ARCHITECTURE.md`, `PHASE_5_TEST_RESULTS.md`, `SECURITY_LIMITATIONS.md`, `MANUAL_VERIFICATION_CHECKLIST.md`, `BUILD_STATUS.md`, `ROADMAP.md`, `README.md`) and full CI verification on `macos-26` (`arm64`).
