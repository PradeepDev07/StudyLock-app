# StudyLock Roadmap

## Phase 0 — Technical Validation & Architecture (Complete)
- [x] Verify target Mac telemetry (`MacBookAir10,1`, macOS 26.6.2, 8 GB RAM, `admin` user `macki`, 1-min sleep, 5 AM daily shutdown)
- [x] Research macOS API feasibility, entitlements, Keychain/TCC signing constraints, and GitHub Actions `macos-26` runners
- [x] Produce [TECHNICAL_FEASIBILITY.md](TECHNICAL_FEASIBILITY.md), [ARCHITECTURE.md](Documentation/ARCHITECTURE.md), [SECURITY_MODEL.md](Documentation/SECURITY_MODEL.md), and [README.md](README.md)

## Phase 1 — Project Foundation (Verified on CI; Interactive Mac GUI Smoke-Test Pending)
- [x] Configure `XcodeGen` (`project.yml`) for Swift 6, macOS 15.0+, `arm64`, unsandboxed entitlements, and `StudyLockTests`
- [x] Create `.github/workflows/macos-ci.yml` (`macos-26` Apple Silicon runner)
- [x] Implement Design System (`Theme`, `Typography`, `Spacing`, `ButtonStyles`, reusable components)
- [x] Implement SwiftData models (`StudySessionRecord`, `SessionPreset`, `AppPreferences`) & Codable config types (`AllowedApplicationEntry`, `AllowedWebsiteEntry`, `SessionConfigurationDraft`, `StrictnessLevel`)
- [x] Implement explicit `SessionState` & `SessionStateMachine` + unit tests
- [x] Implement App Entry (`StudyLockApp`, `AppDelegate`, `AppCoordinator`, `RootContainerView`) & Navigation shell
- [x] Implement Phase 1 views: Onboarding/Welcome, Dashboard, Session Configuration UI, Presets Overview, History shell, Browser preview shell, Settings
- [x] Build and run `StudyLockTests` on GitHub Actions `macos-26` (`18/18` passing in run `#46614362452`)

## Phase 2 — Session Functionality & Recovery (CI Verified; Manual Mac Smoke & Sleep/Wake Pending)
- [x] Implement `ClockSource` (`SystemClockSource` using `Date` + `mach_continuous_time()` + `kern.bootuuid`) & `SessionClockMonitor`
- [x] Implement `SystemLifecycleMonitor` (`NSWorkspace.willSleepNotification` / `didWakeNotification`, `didBecomeActive`, idempotent `willTerminate`)
- [x] Implement `SessionEngine` lifecycle (start, timestamp countdown, normal/dev-early completion, retry throttling, error visibility, history persistence)
- [x] Implement `ActiveSessionSnapshotStore` (versioned atomic JSON `active_session.json` persistence for crash / restart / 5 AM shutdown recovery)
- [x] Implement Presets CRUD (Backend Development, DSA Practice, Exam Preparation, Deep Work, Custom)
- [x] Implement Active Locked Session HUD (`ActiveSessionView`), `SessionCompletionView` (cross-tab routing), Dashboard live metrics, and `HistoryView`
- [x] Add comprehensive `SessionEngine`, clock, recovery, and lifecycle unit tests (`49/49` passing in CI run `#46630066059`)
- [ ] Deferred beyond Phase 2: Scheduled future start execution (marked `Coming Later` in `SessionSetupView`)
- [ ] Manual macOS verification on MacBook Air M1 (`macOS 26.6.2`): live GUI, force-quit recovery, and hardware sleep/wake cycles

## Phase 3 — Study Environment & Controlled Browser (Implemented & Pending CI Verification)
- [x] Implement `StudyEnvironmentConfiguration`, `StudyEnvironmentRepository`, starter seeding, and full CRUD/validation
- [x] Implement `ApplicationCatalogService` (installed app discovery, `NSOpenPanel` picker, LaunchServices relocation/missing checks, duplicate/self guards)
- [x] Implement `WebsiteNormalization` (IDN/Punycode, IP classification, userinfo/scheme checks) & `WebsiteAllowlistMatcher` (DNS label-boundary matching)
- [x] Remove legacy browser model, WebKit bridge, navigation policy, and view
- [ ] Rebuild Study Browser with Browser V2's single controller-owned WebKit lifecycle, session-snapshot policy, and focused regression tests; macOS build and physical-Mac validation pending
- [x] Implement versioned immutable `EnvironmentSnapshot` & `ActiveSessionSnapshotStore` v2 migration
- [x] Add comprehensive environment, website matching, snapshot, and browser unit tests

## Phase 4 — Restriction Capability, Authorization & Session Integration (Implemented & Pending CI Verification)
- [x] Research official Apple API availability (`Documentation/MACOS_API_RESEARCH.md`)
- [x] Implement `RestrictionCapabilityInspector` (truthful `.supported`, `.unsupported`, `.requiresAuthorization`, `.requiresEntitlement` reporting)
- [x] Implement `RestrictionAuthorizationManager` (explicit App Guard consent, denial/revocation/retry, persisted state)
- [x] Implement `RestrictionPolicy` (`Strict Study`, `Balanced Study`, `Browser-Focused Study`, `Custom`)
- [x] Implement `RestrictionStateMachine`, `RestrictionRecoveryStore`, `BrowserRestrictionProvider`, `MacOSAppRestrictionProvider`, and `RestrictionEngine`
- [x] Integrate `RestrictionEngine` transactionally with `SessionEngine` (start/rollback, completion, cancellation, expiration, crash recovery, lifecycle events)
- [x] Implement truthful `RestrictionStatusCard`, `StudyEnvironmentsView`, updated `SessionSetupView`, `ActiveSessionView`, `DashboardView`, and `SettingsView`
- [x] Add restriction state machine, capability, authorization, provider, and session-integration unit tests
- [ ] Manual macOS verification on MacBook Air M1 (`macOS 26.6.2`) via `Documentation/MANUAL_VERIFICATION_CHECKLIST.md`

## Phase 5 — Accountability, Anti-Bypass, Recovery & Reliability Hardening (CI Verified; Manual Mac Verification Pending)
- [x] Implement `PasswordHasher` (PBKDF2-HMAC-SHA256, 310,000 iterations, 32-byte salt, constant-time compare, buffer zeroization) & `RecoveryKeyGenerator` (24-char 120-bit key)
- [x] Implement `LegacyMacOSKeychainStore` behind testable `KeychainCredentialStoring`
- [x] Implement `GuardianAuthorizationService` (setup, confirmation, verification, password change, recovery-key reset/regeneration, removal)
- [x] Implement `AuthorizationRateLimiter` (HMAC-signed, `mach_continuous_time` + wall-clock persisted progressive cooldowns)
- [x] Implement `SessionIntegrityService` (HMAC-SHA256 manifest across `ActiveSessionSnapshot` v3, `StudySessionRecord`, and `PersistedRestrictionState` v2)
- [x] Harden `RestrictionEngine` & `SessionEngine` with `.uncertain` restriction state and provider health reconciliation
- [x] Implement `SecurityAuditLog` (HMAC-chained tamper-evident event trail with zero secret/URL leakage)
- [x] Implement automatic force-quit protection (`WatchdogService` with `~/Library/LaunchAgents/com.studylock.watchdog.plist`, `PathState` `KeepAlive`, long-lived watcher, persisted-lock-aware loop breaker, and clean removal)
- [x] Implement Guardian Setup/Auth/Audit/Watchdog UI and add comprehensive `Tests/SecurityTests/` (`77/77` CI tests passing in run `#46678578236`)
- [ ] Manual macOS verification on MacBook Air M1 (`macOS 26.6.2`) via `Documentation/MANUAL_VERIFICATION_CHECKLIST.md`

## Phase 6 — Release Packaging, Code Signing & GitHub Release Automation (Implemented Locally; Pending Push & CI Verification)
- [x] Audit signing, entitlements, Hardened Runtime, notarization, and persistent storage (`Documentation/PHASE_6_RELEASE_PLAN.md`)
- [x] Implement single-source versioning (`VERSION`, `project.yml`, `scripts/resolve-version.sh`, `AppVersionInfo`, `Tests/SystemTests/ReleaseVersionTests.swift`)
- [x] Implement dual-mode release verification, signing, conditional `notarytool` notarization/stapling, ZIP validation & release notes scripts (`scripts/`)
- [x] Create tag-triggered GitHub Release workflow (`.github/workflows/release.yml` on `v*` tags + `workflow_dispatch`) and align `.github/workflows/macos-ci.yml`
- [x] Write release, installation, upgrade, uninstallation, and checklist documentation (`Documentation/`)
- [ ] Commit, push to GitHub, verify `StudyLock macOS CI` + `release.yml` (`workflow_dispatch` dry run with `v1.0.0-beta.1`), and record CI artifacts in `BUILD_STATUS.md`

## Phase 6.1 — Real Mac Installation & Upgrade Verification (Hard Gate Before Phase 7)
- [ ] Verify SHA-256 checksum, `arm64` binary architecture, `codesign --verify --deep --strict`, and Gatekeeper flow on physical Mac (`MacBookAir10,1`, `macOS 26.6.2`)
- [ ] Verify fresh installation in `/Applications/StudyLock.app` and `Installed Build` version display in Settings
- [ ] Verify live Legacy Keychain ACL behavior, Watchdog `launchd` crash relaunch (`kill -9`), and sleep/wake recovery
- [ ] Verify non-destructive upgrade preservation of Study Environments, History, `security_audit.json`, and Keychain `com.studylock.app.security` across app replacement
- [ ] Verify safe uninstallation procedure (`Documentation/UNINSTALLATION.md`)
- [ ] Tag and publish initial prerelease `v1.0.0-beta.1` only after Phase 6 CI and Phase 6.1 hardware checks pass

## Phase 7 — Product Polish & UX Completion
- [ ] Refine onboarding, Settings, Study Browser, and Guardian modal UX ergonomics informed by Phase 6.1 hardware feedback
- [ ] Review scheduled session UX (`Coming Later`) and accessibility/keyboard-navigation polish

## Phase 8 — Private Beta Testing
- [ ] Distribute prerelease (`v1.0.0-beta.*`) to controlled beta testers (`Documentation/RELEASE_CHECKLIST.md`)
- [ ] Triage crash recovery, Keychain ACL, and restriction reliability feedback

## Phase 9 — Public Release
- [ ] Provision Developer ID Application certificate + Apple Notarization credentials in GitHub Actions secrets
- [ ] Tag and publish notarized, Gatekeeper-accepted `v1.0.0` release
