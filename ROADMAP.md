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

## Phase 3 — Built-in Restricted Browser (`WKWebView`)
- [ ] Implement `DomainRuleMatcher` (strict URL normalization, IDN/punycode handling, optional subdomain matching)
- [ ] Implement `BrowserPolicyEngine` + `WKNavigationDelegate` + `WKUIDelegate` (navigation, server redirects, popups, blocked schemes)
- [ ] Implement custom Blocked Navigation Page & read-only session integration
- [ ] Add bypass-prevention unit tests + verify CI build

## Phase 4 — Guardian Authorization & Security
- [ ] Implement `PasswordHasher` (PBKDF2-HMAC-SHA256, random salt, constant-time compare)
- [ ] Implement `KeychainStore` (Legacy macOS Keychain compatible with ad-hoc/self-signed builds)
- [ ] Implement `LockIntegritySigner` (HMAC-SHA256 protection for active lock snapshot & lockout state)
- [ ] Implement `RateLimiter` (exponential backoff persisted across restarts)
- [ ] Implement Guardian Setup (password + one-time 24-char Recovery Key), Guardian Unlock screen, Emergency Recovery flow, and `applicationShouldTerminate` quit interception
- [ ] Add security unit tests + verify CI build

## Phase 5 — Application Restriction & Lockdown
- [ ] Implement `InstalledAppCatalog` (discovering apps from `/Applications`, `~/Applications`, `/System/Applications`)
- [ ] Implement `AppRestrictionCoordinator` (unsandboxed `NSWorkspace` monitoring, protected OS safe-list, blocking unapproved apps & browsers including `Comet`)
- [ ] Implement `FocusPresentationController` (Single-App Kiosk `PresentationOptions`)
- [ ] Implement `WatchdogService` (`~/Library/LaunchAgents` `PathState` `KeepAlive` while locked) & Accessibility readiness UI
- [ ] Add restriction unit tests + verify CI build

## Phase 6 — Hardening & Hardware Verification
- [ ] Sleep/wake soak testing (1-minute idle sleep cycles) & 5 AM shutdown/reboot simulation
- [ ] Forward clock jump tampering tests & lock snapshot tamper detection tests
- [ ] Guardian brute-force persistence & browser redirect matrix verification
- [ ] Full manual verification checklist on MacBook Air M1 (macOS 26.6.2)

## Phase 7 — Cloud Release & Polishing
- [ ] Add GitHub Release packaging workflow (`v*` tags -> `StudyLock-arm64.zip` + SHA-256)
- [ ] Add optional self-signed `.p12` CI signing workflow configuration via GitHub Secrets
- [ ] Finalize documentation & release guide
