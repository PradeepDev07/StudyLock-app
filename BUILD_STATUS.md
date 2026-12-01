# StudyLock Build Status

| Field | Value |
|---|---|
| **Current Phase** | Phase 2 — Session Functionality & Recovery (CI Build & Unit Tests Verified; Live macOS GUI & Hardware Sleep/Wake Verification Pending) |
| **Target Platform** | macOS 15.0+ (`arm64` Apple Silicon; target user OS: macOS 26.6.2) |
| **CI Runner** | GitHub Actions `macos-26` (`macos-26-arm64`, OS `26.7.2` Build `25G332`) |
| **Toolchain Verified** | `Xcode 26.6` (`17F113`), `Apple Swift 6.3.3` (`Swift 6.0` mode), `XcodeGen 2.48.0`, SDK `macosx26.5` |
| **Verified Code & Test CI Run** | [#46630066059](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46630066059) — **Success** (commit `0c8043c`) |
| **Build Result** | `xcodegen generate` succeeded; Debug test build & Release `arm64` build succeeded with 0 Swift compiler warnings |
| **Test Result** | `49 / 49` tests passed (`8` in `PersistenceAndDraftTests`, `9` in `SessionClockTests`, `12` in `SessionEngineLifecycleTests`, `10` in `SessionRecoveryAndDashboardTests`, `10` in `SessionStateMachineTests`), `0` failures, `0` skipped |
| **Latest Verified Artifact** | [`StudyLock-arm64.zip`](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46630066059/artifacts/15477723288) (`551,818` bytes; SHA-256 `8fc0e5a6ed0cc36cc0b7d9999e481888daca69eb2c9ef31f20d4d93adde88aff`) |

## Features Verified (Phase 1 + Phase 2 Scope)
- **Project Scaffolding & CI:** `XcodeGen` (`project.yml`) generates `StudyLock` and `StudyLockTests`; GitHub Actions `macos-26` builds, unit-tests, ad-hoc signs (`codesign --verify --strict`), and packages `StudyLock-arm64.zip` + `.sha256`.
- **Session Lifecycle (`SessionEngine`):** Session validation, active-session conflict prevention, SwiftData + snapshot transactional startup/rollback, idempotent completion, completion persistence rollback with throttled retry (`15s` cooldown + explicit `retryPendingCompletion()`), and `AppCoordinator` navigation/error surfacing (`displayedErrorMessage`, cross-tab `SessionCompletionView` routing).
- **Timestamp Clock (`ClockSource` / `SessionClockMonitor`):** `SystemClockSource` (`Date`, `mach_continuous_time()`, `kern.bootuuid`), drift-free `SessionTimingCalculator` (immune to forward/backward same-boot wall-clock jumps with reboot fallback), single-task `SessionClockMonitor`, and automated `SessionClockMonitor -> SessionEngine` expiration.
- **Persistence & Crash Recovery (`ActiveSessionSnapshotStore` / `SessionPersistenceService`):** Versioned atomic JSON `active_session.json` snapshots (`schemaVersion == 1`), SwiftData `SwiftDataSessionPersistenceService`, launch recovery across restarts/crashes/expired-while-closed/missing or corrupted snapshots/missing `startedAt`/duplicate active records, and surfaced recovery/snapshot errors.
- **System Lifecycle Bridging (`SystemLifecycleMonitor`):** Synchronous main-thread `NSWorkspace.willSleepNotification`, `NSWorkspace.didWakeNotification`, `NSApplication.didBecomeActiveNotification`, and idempotent `NSApplication.willTerminateNotification` handling tested with injected notification centers.
- **Dashboard, History & Dev Mode:** `DashboardMetrics` real SwiftData totals (excluding active/unstarted/cancelled), `ActiveSessionView`, `SessionCompletionView`, deduplicated `HistoryView`, Presets CRUD, and `DEV / TESTING ONLY` 10s/30s/60s test sessions.
- **Scheduled Start Status:** Explicitly deferred past Phase 2; interactive scheduling controls are removed from `SessionSetupView` and `SessionEngine.startSession` rejects `hasScheduledStart == true`.

## Deferred to Later Phases (Not Phase 2 Scope)
- **Phases 3–5:** Built-in `WKWebView` restricted browser (placeholder view only), Guardian password/keychain exit authentication, and unsandboxed `NSWorkspace` App Guard / Focus Kiosk enforcement.
- **Scheduled Future Start:** Deferred from Phase 2 (`Coming Later` notice in `SessionSetupView`).

## Known Limitations & Unverified Items
- **Interactive macOS GUI & Hardware Verification:** Developing in Linux GitHub Codespaces (`x86_64`) without a live macOS desktop means SwiftUI rendering, `NSOpenPanel`, live 1-second UI updates, real force-quit recovery, and physical MacBook Air M1 (`macOS 26.6.2`) lid-close sleep/wake cycles are **NOT VERIFIED** by CI and require manual verification using the `StudyLock-arm64.zip` artifact.
- **Xcode Build Log Notice:** `appintentsmetadataprocessor` logs `Metadata extraction skipped. No AppIntents.framework dependency found.` during Release/Debug builds (benign Xcode 26 tool message; no App Intents are used).
