# StudyLock Build Status

| Field | Value |
|---|---|
| **Current Phase** | Phase 1 — Project Foundation (Verified on CI; live macOS GUI launch not verified from Codespace) |
| **Target Platform** | macOS 15.0+ (`arm64` Apple Silicon; target user OS: macOS 26.6.2) |
| **CI Runner** | GitHub Actions `macos-26` (`macos-26-arm64`, OS `26.7.2` Build `25G332`) |
| **Toolchain Verified** | `Xcode 26.6` (`17F113`), `Apple Swift 6.3.3` (`Swift 6.0` mode), `XcodeGen 2.48.0`, SDK `macosx26.5` |
| **Latest CI Run** | [#46614362452](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46614362452) — **Success** (commit `256cc8a`) |
| **Build Result** | `xcodegen generate` succeeded; Debug test build & Release `arm64` build succeeded with 0 Swift compiler warnings |
| **Test Result** | `18 / 18` tests passed (`10` in `SessionStateMachineTests`, `8` in `PersistenceAndDraftTests`), `0` failures, `0` skipped |
| **Latest Artifact** | [`StudyLock-arm64.zip`](https://github.com/PradeepDev07/StudyLock-app/actions/runs/46614362452/artifacts/15470056443) (`387,165` bytes; SHA-256 `c5b5e462759ad70b4c64341d8be3768ceb04719a66b5380c885b715cf2b729a4`) |

## Features Verified (Phase 1 Scope)
- **Project Scaffolding & CI:** `XcodeGen` (`project.yml`) generates `StudyLock` and `StudyLockTests`; GitHub Actions CI builds, tests, ad-hoc signs (`codesign --verify --strict`), and packages `StudyLock-arm64.zip` + `.sha256`.
- **`SessionState` & `SessionStateMachine`:** Exhaustive transition validation, guardian authorization check, configuration cancellation, and recovery state initialization verified across 10 unit tests.
- **Models & Validation:** `SessionConfigurationDraft` (including `goal`, duration `5...720` min, scheduled start validation), `AllowedWebsiteEntry` normalization & domain validation, `StudySessionRecord` creation & focused-time bounds verified by unit tests.
- **SwiftData Persistence:** `PersistenceContainer` (in-memory and disk-backed restart recovery) and idempotent `SeedDataProvider` (4 default presets + `AppPreferences`) verified by unit tests.
- **Coordinator Logic:** `AppCoordinator` navigation, preferences defaults, cancellation, and onboarding completion verified by unit tests.

## Incomplete / Deferred to Later Phases (Not Phase 1 Scope)
- **Phase 2:** Live `SessionEngine`, `SessionClockMonitor` (`CLOCK_CONTINUOUS_RAW` + sleep/wake), `ActiveLockSnapshotStore`, active countdown HUD, and actual session execution/completion from UI (`Start Session` button is explicitly labeled `Enables in Phase 2`).
- **Phases 3–5:** Built-in `WKWebView` restricted browser (placeholder view only), Guardian exit authentication, and unsandboxed `NSWorkspace` App Guard / Focus Kiosk enforcement.

## Known Limitations & Unverified Items
- **Interactive GUI Runtime Verification:** Developing in Linux GitHub Codespaces (`x86_64`) without a live macOS desktop means interactive SwiftUI window rendering, `NSOpenPanel`, and physical launch on macOS 26.6.2 are **NOT VERIFIED** here and should be smoke-tested using the CI artifact on the target MacBook Air M1.
- **Xcode Build Log Notice:** `appintentsmetadataprocessor` logs `Metadata extraction skipped. No AppIntents.framework dependency found.` during Release/Debug builds (benign Xcode 26 tool message; no App Intents are used in Phase 1).

## Next Phase Recommendation
Proceed to **Phase 2 — Session Functionality & Recovery** (`SessionClockMonitor`, `SessionEngine`, `ActiveLockSnapshotStore`, active countdown HUD, completion screen, and live session history persistence), after optionally smoke-testing the Phase 1 CI `.app` artifact on your Mac.
