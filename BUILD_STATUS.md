# StudyLock Build Status

| Field | Value |
|---|---|
| **Current Phase** | Phase 5 — Accountability, Anti-Bypass, Recovery & Reliability Hardening (CI Build & Unit Tests Verified; Interactive macOS GUI & Hardware Verification Pending) |
| **Target Platform** | macOS 15.0+ (`arm64` Apple Silicon; target user OS: macOS 26.6.2) |
| **CI Runner** | GitHub Actions `macos-26` (`macos-26-arm64`, OS `26.7.2` Build `25G332`) |
| **Toolchain Verified** | `Xcode 26.6`, `Apple Swift 6.3.3` (`Swift 6.0` mode, strict concurrency), `XcodeGen 2.48.0`, SDK `MacOSX26.5` |
| **Verified Code & Test CI Run** | [#46678578236](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46678578236) (Job `142753252484`) — **Success** (commit `3747f81`) |
| **Build Result** | `xcodegen generate` succeeded; Debug test build & Release `arm64` build succeeded with 0 Swift compiler warnings; `codesign --verify --strict` passed |
| **Test Result** | `77 / 77` tests passed (`2` in `EnvironmentSnapshotTests`, `4` in `GuardianAndRecoveryKeyTests`, `8` in `PersistenceAndDraftTests`, `2` in `RateLimiterAndAuditLogTests`, `5` in `RestrictionEngineAndSessionIntegrationTests`, `3` in `RestrictionStateMachineAndCapabilityTests`, `9` in `SessionClockTests`, `12` in `SessionEngineLifecycleTests`, `3` in `SessionIntegrityRecoveryAndWatchdogTests`, `10` in `SessionRecoveryAndDashboardTests`, `10` in `SessionStateMachineTests`, `2` in `StudyBrowserTests`, `4` in `StudyEnvironmentRepositoryTests`, `3` in `WebsiteNormalizationAndMatcherTests`), `0` failures, `0` skipped |
| **Latest Verified Artifact** | [`StudyLock-arm64.zip`](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46678578236/artifacts/15505056674) (`1,309,083` bytes; `dist/StudyLock-arm64.zip` SHA-256 `ee4aed64395bb07cc2acfdd9c7b5b55a47b0339de482ac02067e7bc11ffeb3dc`) |

## Features Verified (Phases 1–5 Scope)
- **Project Scaffolding & CI:** `XcodeGen` (`project.yml`) generates `StudyLock` and `StudyLockTests`; GitHub Actions `macos-26` builds, unit-tests, ad-hoc signs (`codesign --verify --strict`), and packages `StudyLock-arm64.zip` + `.sha256`.
- **Study Environments (`StudyEnvironmentRepository` / `ApplicationCatalogService`):** SwiftData-backed environment CRUD, rename, duplicate, delete with last-environment protection, default environment tracking, installed macOS app discovery, `NSOpenPanel` picker, LaunchServices relocation/missing bundle validation, and duplicate/self guards.
- **Website Normalization & Matching (`WebsiteNormalization` / `WebsiteAllowlistMatcher`):** IDN/Punycode normalization, IPv4/IPv6 rejection, scheme/userinfo checks, and strict DNS label-boundary matching.
- **Controlled Study Browser (`StudyBrowserViewModel` / `StudyBrowserNavigationPolicy`):** `WKWebView` with strict allowlist navigation, redirect/subframe/popup blocking, and safe blocked-navigation UI.
- **Restriction Engine & Session Lifecycle (`RestrictionEngine` / `SessionEngine`):** Capability inspection, explicit App Guard consent, configurable policies, `RestrictionStateMachine` (including `.uncertain`), transactional activation/rollback, idempotent deactivation, sleep/wake/restart recovery, and signed `active_session.json` v3 / `restriction_state.json` v2 stores.
- **Phase 5 — Guardian Authorization & Keychain (`GuardianAuthorizationService` / `PasswordHasher` / `LegacyMacOSKeychainStore`):** Centralized Guardian service, PBKDF2-HMAC-SHA256 (`310,000` iterations, 32-byte salt, constant-time verify), legacy macOS Keychain storage compatible with ad-hoc CI builds, password change, removal (blocked during active lock), and early-cancel / quit / App Guard revocation enforcement.
- **Phase 5 — Recovery Key System (`RecoveryKeyGenerator`):** 24-character (120-bit entropy) Base32 Crockford-like recovery key, one-time presentation, save confirmation, mandatory re-entry check, recovery-based password reset, and key regeneration.
- **Phase 5 — Rate Limiting, Integrity & Audit Log (`AuthorizationRateLimiter` / `SessionIntegrityService` / `SecurityAuditLog`):** Monotonic-time (`mach_continuous_time`) + wall-clock persistent signed rate limiting, HMAC-SHA256 signed `SessionIntegrityManifest` + crash-recovery reconciliation without erasing history, and chained HMAC-SHA256 audit log leaking zero secrets.
- **Phase 5 — Optional Relaunch Watchdog (`WatchdogService`):** Disabled-by-default opt-in `launchd` LaunchAgent (`com.studylock.watchdog.plist` with `PathState` `KeepAlive`, `ThrottleInterval = 15s`, and 3-in-90s loop breaker) with one-click disable & removal.

## Known Limitations & Unverified Items
- **User-Space macOS Threat Model:** Full admin-user bypass vectors and Keychain boundaries are documented in [SECURITY_LIMITATIONS.md](Documentation/SECURITY_LIMITATIONS.md).
- **Unavailable OS-Level Screen Time / Filtering APIs:** `FamilyControls` and `ManagedSettings` are unavailable on native macOS desktop targets (iOS/iPadOS/Mac Catalyst only), and `NetworkExtension` (`NEFilterDataProvider`) requires Apple-approved System Extension entitlements unavailable to personal ad-hoc builds.
- **Interactive macOS GUI & Hardware Verification:** Developing in Linux Codespaces without a live macOS desktop means live Legacy Keychain ACL prompts, SwiftUI modal/sheet UX, `NSOpenPanel`, live `launchctl` Watchdog relaunch after `kill -9`, live external app termination, and physical MacBook Air M1 (`macOS 26.6.2`) sleep/wake cycles are **NOT VERIFIED** by CI and require manual verification using [MANUAL_VERIFICATION_CHECKLIST.md](Documentation/MANUAL_VERIFICATION_CHECKLIST.md).
- **Xcode Build Log Notice:** `appintentsmetadataprocessor` logs `Metadata extraction skipped. No AppIntents.framework dependency found.` during Release/Debug builds (benign Xcode 26 tool message; no App Intents are used).
